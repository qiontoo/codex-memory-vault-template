param(
    [string]$VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [string]$OutputFile,
    [string]$IndexFile,
    [string]$AuditFile,
    [int]$StaleAgeDays = 90,
    [int]$NowEntryMaxChars = 200,
    [int]$UpdateDriftDays = 7
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Read-Utf8([string]$Path) {
    return ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Path))).TrimStart([char]0xFEFF)
}

function Write-Utf8NoBom([string]$Path, [string]$Content) {
    [IO.File]::WriteAllText($Path, $Content, [Text.UTF8Encoding]::new($false))
}

function Write-JsonAtomic([string]$Path, [string]$Content) {
    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        [IO.Directory]::CreateDirectory($directory) | Out-Null
    }

    $temporaryPath = Join-Path $directory ((Split-Path -Leaf $Path) + '.tmp-' + [guid]::NewGuid().ToString('N'))
    $backupPath = Join-Path $directory ((Split-Path -Leaf $Path) + '.replace-backup-' + [guid]::NewGuid().ToString('N'))
    try {
        Write-Utf8NoBom $temporaryPath $Content
        $null = Read-Utf8 $temporaryPath | ConvertFrom-Json
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            [IO.File]::Replace($temporaryPath, $Path, $backupPath, $true)
            Remove-Item -LiteralPath $backupPath -Force
        } else {
            [IO.File]::Move($temporaryPath, $Path)
        }
    } finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryPath -Force
        }
        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            Remove-Item -LiteralPath $backupPath -Force
        }
    }
}

function Get-RelativePathSafe([string]$Base, [string]$Path) {
    $baseFull = [IO.Path]::GetFullPath((Resolve-Path $Base).Path).TrimEnd('\') + '\'
    $pathFull = [IO.Path]::GetFullPath($Path)
    $baseUri = [Uri]$baseFull
    $pathUri = [Uri]$pathFull
    return [Uri]::UnescapeDataString($baseUri.MakeRelativeUri($pathUri).ToString()).Replace('/', '\')
}

function Test-HasFrontmatter([string]$Content) {
    return $Content -match '(?s)^---\r?\n.*?\r?\n---(?:\r?\n|$)'
}

function Test-FrontmatterScalar([string]$Value) {
    $trimmed = $Value.Trim()
    if (-not $trimmed) { return $true }

    $first = $trimmed.Substring(0, 1)
    if ($first -eq '"' -or $first -eq "'") {
        $quote = $first
        $escaped = $false
        $closing = -1
        for ($index = 1; $index -lt $trimmed.Length; $index++) {
            $character = $trimmed.Substring($index, 1)
            if ($quote -eq '"' -and $character -eq '\' -and -not $escaped) {
                $escaped = $true
                continue
            }
            if ($character -eq $quote -and -not $escaped) {
                $closing = $index
                break
            }
            $escaped = $false
        }
        if ($closing -lt 0 -or $trimmed.Substring($closing + 1).Trim()) { return $false }
        return $true
    }

    $open = $null
    $close = $null
    if ($first -eq '[') { $open = '['; $close = ']' }
    elseif ($first -eq '{') { $open = '{'; $close = '}' }
    if ($null -eq $open) {
        if ($trimmed.IndexOf('"') -ge 0 -or $trimmed.IndexOf("'") -ge 0) { return $false }
        return $true
    }

    $depth = 0
    $quote = $null
    $escaped = $false
    for ($index = 0; $index -lt $trimmed.Length; $index++) {
        $character = $trimmed.Substring($index, 1)
        if ($null -ne $quote) {
            if ($quote -eq '"' -and $character -eq '\' -and -not $escaped) {
                $escaped = $true
                continue
            }
            if ($character -eq $quote -and -not $escaped) { $quote = $null }
            $escaped = $false
            continue
        }
        if ($character -eq '"' -or $character -eq "'") {
            $quote = $character
            continue
        }
        if ($character -eq $open) { $depth++ }
        elseif ($character -eq $close) { $depth-- }
        elseif ($character -eq '[' -or $character -eq ']' -or $character -eq '{' -or $character -eq '}') {
            if ($character -ne $open -and $character -ne $close) { return $false }
        }
        if ($depth -lt 0) { return $false }
    }
    return $depth -eq 0 -and $null -eq $quote
}

function Get-Frontmatter([string]$Content) {
    $match = [regex]::Match($Content, '(?s)^---\r?\n(.*?)\r?\n---(?:\r?\n|$)')
    if (-not $match.Success) {
        return [pscustomobject]@{ Data = @{}; Valid = $false; Errors = @('missing_or_unclosed') }
    }

    $frontmatter = @{}
    $currentKey = $null
    $errors = New-Object System.Collections.Generic.List[string]
    $lineNumber = 1
    foreach ($line in ($match.Groups[1].Value -split "\r?\n")) {
        $lineNumber++
        if ([string]::IsNullOrWhiteSpace($line) -or $line -match '^\s*#') { continue }

        $keyValue = [regex]::Match($line, '^([A-Za-z][A-Za-z0-9_-]*):[ \t]*(.*)$')
        if ($keyValue.Success) {
            $currentKey = $keyValue.Groups[1].Value
            if ($frontmatter.ContainsKey($currentKey)) {
                $null = $errors.Add("duplicate_key_line_$lineNumber")
                continue
            }
            $value = $keyValue.Groups[2].Value.Trim()
            if (-not (Test-FrontmatterScalar $value)) {
                $null = $errors.Add("invalid_value_line_$lineNumber")
            }
            if ($value) {
                if ($value.StartsWith('[') -and $value.EndsWith(']')) {
                    $inner = $value.Substring(1, $value.Length - 2).Trim()
                    $frontmatter[$currentKey] = if ($inner) {
                        @($inner -split ',' | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ })
                    } else { @() }
                } else { $frontmatter[$currentKey] = $value.Trim('"', "'") }
            } else { $frontmatter[$currentKey] = @() }
            continue
        }

        $listItem = [regex]::Match($line, '^(\s+)-[ \t]+(.+?)\s*$')
        if ($listItem.Success -and $currentKey -and $frontmatter[$currentKey] -is [System.Collections.IList]) {
            if (-not (Test-FrontmatterScalar $listItem.Groups[2].Value.Trim())) {
                $null = $errors.Add("invalid_list_item_line_$lineNumber")
                continue
            }
            if (-not ($frontmatter[$currentKey] -is [System.Collections.IList])) {
                $frontmatter[$currentKey] = @($frontmatter[$currentKey])
            }
            $frontmatter[$currentKey] += $listItem.Groups[2].Value.Trim().Trim('"', "'")
            continue
        }

        if ($line -match '^\s*-') {
            $null = $errors.Add("invalid_list_owner_line_$lineNumber")
            continue
        }
        if ($line -match '^\s+') {
            $null = $errors.Add("invalid_indented_metadata_line_$lineNumber")
            continue
        }
        $null = $errors.Add("invalid_metadata_line_$lineNumber")
    }
    return [pscustomobject]@{ Data = $frontmatter; Valid = $errors.Count -eq 0; Errors = @($errors) }
}

function Resolve-WikiTarget([string]$VaultPath, [string]$Target, [array]$MarkdownFiles) {
    $clean = ($Target -split '\|')[0]
    $clean = ($clean -split '#')[0].Trim()
    if ([string]::IsNullOrWhiteSpace($clean)) { return $true }

    $candidate = Join-Path $VaultPath ($clean.Replace('/', '\'))
    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $true }
    if (Test-Path -LiteralPath ($candidate + '.md') -PathType Leaf) { return $true }

    $leaf = Split-Path $clean -Leaf
    $matches = $MarkdownFiles | Where-Object { [IO.Path]::GetFileNameWithoutExtension($_.Name) -eq $leaf }
    return @($matches).Count -gt 0
}

function Add-IndexValue([hashtable]$Index, [string]$Key, [string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Key)) { return }
    if (-not $Index.ContainsKey($Key)) { $Index[$Key] = New-Object System.Collections.Generic.List[string] }
    if (-not $Index[$Key].Contains($Value)) { $Index[$Key].Add($Value) }
}

function Test-IsRetrievalCorpusPath([string]$RelativePath) {
    $path = $RelativePath.Replace('\', '/')
    if ($path -match '(?i)\.md\.bak-[^/]+$') { return $false }
    if ($path -match '^(raw|templates|archive|agent/evals)(/|$)') { return $false }
    if ($path -in @('AGENTS.md', 'MOC.md', 'TODO.md', 'now.md', 'user.md')) { return $true }
    return $path -match '^(kb|agent|tasks|references)/'
}

function Test-IsKnowledgeWorktreePath([string]$RelativePath) {
    $path = $RelativePath.Replace('\', '/')
    if ($path -notmatch '(?i)\.md$') { return $false }
    return Test-IsRetrievalCorpusPath $path
}

function Get-KnowledgeWorktreeChanges([string]$VaultPath) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
        return [ordered]@{ status = 'unavailable'; paths = @() }
    }

    try {
        $insideWorktree = & git -c core.safecrlf=false -C $VaultPath rev-parse --is-inside-work-tree 2>$null
        if ($LASTEXITCODE -ne 0 -or $insideWorktree -ne 'true') {
            return [ordered]@{ status = 'unavailable'; paths = @() }
        }

        $paths = @()
        $paths += @(& git -c core.safecrlf=false -C $VaultPath diff --name-only HEAD -- 2>$null)
        if ($LASTEXITCODE -ne 0) { throw 'git diff failed' }
        $paths += @(& git -c core.safecrlf=false -C $VaultPath ls-files --others --exclude-standard 2>$null)
        if ($LASTEXITCODE -ne 0) { throw 'git ls-files failed' }
        $knowledgePaths = @($paths | Where-Object { $_ -and (Test-IsKnowledgeWorktreePath $_) } | Sort-Object -Unique)
        return [ordered]@{
            status = if ($knowledgePaths.Count -gt 0) { 'dirty' } else { 'clean' }
            paths = $knowledgePaths
        }
    } catch {
        return [ordered]@{ status = 'unavailable'; paths = @() }
    }
}

function Get-GitFileChangeInfo([string]$VaultPath, [string]$RelativePath) {
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return $null }
    $gitPath = $RelativePath.Replace('\', '/')
    try {
        $commit = (& git -c core.safecrlf=false -C $VaultPath log -1 --format=%H -- $gitPath 2>$null).Trim()
        if ($LASTEXITCODE -ne 0 -or -not $commit) { return $null }
        $modified = (& git -c core.safecrlf=false -C $VaultPath log -1 --format=%cs -- $gitPath 2>$null).Trim()
        if ($LASTEXITCODE -ne 0 -or -not $modified) { return $null }
        $change = @(& git -c core.safecrlf=false -C $VaultPath diff-tree --root --no-commit-id --name-status -r $commit -- $gitPath 2>$null)
        if ($LASTEXITCODE -ne 0) { return $null }
        return [pscustomobject]@{
            modified = [datetime]::ParseExact($modified, 'yyyy-MM-dd', $null)
            initial_add = @($change | Where-Object { $_ -match '^A\s' }).Count -gt 0
        }
    } catch {
        return $null
    }
}

function Get-Sha256Text([string]$Text) {
    $sha256 = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha256.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha256.Dispose()
    }
}

function Get-TaskLines([string]$Path, [string]$Prefix) {
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    $content = Read-Utf8 $Path
    $items = @()
    foreach ($match in [regex]::Matches($content, '(?m)^- \[[ xX]\]\s+(.+)$')) {
        $text = $match.Groups[1].Value.Trim()
        $normalized = ($text -replace '\[\[([^\]|]+)(\|[^\]]+)?\]\]', '$1').ToLowerInvariant()
        $normalized = ($normalized -replace '[`*_\[\]（）()，,。.;；:：\s]+', ' ').Trim()
        if ($normalized) {
            $items += [pscustomobject]@{ source = $Prefix; text = $text; normalized = $normalized }
        }
    }
    return $items
}

function Get-EnabledCommunityPlugins([string]$VaultPath) {
    $path = Join-Path $VaultPath '.obsidian\community-plugins.json'
    if (-not (Test-Path -LiteralPath $path)) {
        return [pscustomobject]@{ status = 'missing'; plugins = @() }
    }
    try {
        $plugins = Read-Utf8 $path | ConvertFrom-Json
        return [pscustomobject]@{ status = 'valid'; plugins = $plugins }
    } catch {
        return [pscustomobject]@{ status = 'invalid'; plugins = @() }
    }
}

function Get-CommunityPluginManifestStatus([string]$VaultPath, [string]$PluginId) {
    $pluginsPath = Join-Path $VaultPath '.obsidian\plugins'
    if (-not (Test-Path -LiteralPath $pluginsPath -PathType Container)) { return 'missing' }

    $hasInvalidManifest = $false

    foreach ($pluginDirectory in (Get-ChildItem -LiteralPath $pluginsPath -Directory)) {
        $manifestPath = Join-Path $pluginDirectory.FullName 'manifest.json'
        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { continue }
        try {
            $manifest = Read-Utf8 $manifestPath | ConvertFrom-Json
            if ($manifest.id -eq $PluginId) { return 'valid' }
        } catch {
            $hasInvalidManifest = $true
            continue
        }
    }
    if ($hasInvalidManifest) { return 'invalid' }
    return 'missing'
}

function Get-JsonSettings([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [pscustomobject]@{ status = 'missing'; data = $null }
    }
    try {
        return [pscustomobject]@{ status = 'valid'; data = (Read-Utf8 $Path | ConvertFrom-Json) }
    } catch {
        return [pscustomobject]@{ status = 'invalid'; data = $null }
    }
}

$vault = (Resolve-Path $VaultPath).Path
if (-not $OutputFile) { $OutputFile = Join-Path $vault 'agent\last-health.json' }
if (-not $IndexFile) { $IndexFile = Join-Path $vault 'agent\memory-index.json' }
if (-not $AuditFile) { $AuditFile = Join-Path $vault 'agent\audit-score.json' }

$mdFiles = Get-ChildItem -LiteralPath $vault -Recurse -Force -File -Filter '*.md' |
    Where-Object {
        $_.FullName -notmatch '\\(\.obsidian|\.git|\.omo)\\' -and
        $_.FullName -notmatch '\\agent\\evals\\' -and
        $_.FullName -notmatch '\\raw\\recovery\\' -and
        $_.Name -notmatch '(?i)\.md\.bak-[^\\/]+$'
    } |
    Sort-Object FullName

$requiredNames = @('AGENTS.md', 'MOC.md', 'TODO.md', 'now.md', 'user.md')
$missingRequired = foreach ($name in $requiredNames) {
    if (-not (Test-Path -LiteralPath (Join-Path $vault $name))) { $name }
}

$missingFrontmatter = @()
$brokenLinks = @()
$largeActive = @()
$staleByAge = @()
$sensitivePages = @()
$indexedSensitivePages = @()
$sensitiveMissingReviewAfter = @()
$sensitiveMissingVerificationSection = @()
$currentAuthorityFindings = @()
$reviewDue = @()
$invalidUpdatedDates = @()
$invalidMetadataValues = @()
$updatedBeforeModified = @()
$integrationFindings = @()
$filesIndex = @()
$tagIndex = @{}
$scopeIndex = @{}
$sourceFingerprintLines = @('schema=2', 'algorithm=metadata-lexical-v1')
$threshold = (Get-Date).AddDays(-$StaleAgeDays)
$today = (Get-Date).Date
$allowedTypes = @('index', 'protocol', 'ledger', 'receipt', 'task', 'person', 'project', 'note')
$allowedStatuses = @('active', 'draft', 'paused', 'done', 'archived', 'stale')
$verificationHeading = '## ' + (-join ([char[]]@(0x5F53, 0x524D, 0x72B6, 0x6001, 0x4E0E, 0x6838, 0x9A8C)))
$verificationDateLabel = -join ([char[]]@(0x6838, 0x9A8C, 0x65E5, 0x671F, 0xFF1A))
$currentFactLabel = -join ([char[]]@(0x5F53, 0x524D, 0x4E8B, 0x5B9E, 0xFF1A))
$liveVerificationLabel = -join ([char[]]@(0x5B9E, 0x65F6, 0x6838, 0x9A8C, 0x5165, 0x53E3, 0xFF1A))
$knowledgeWorktreeChanges = Get-KnowledgeWorktreeChanges $vault
$dirtyKnowledgePaths = @($knowledgeWorktreeChanges.paths | ForEach-Object { $_.Replace('\', '/') })

foreach ($file in $mdFiles) {
    $content = Read-Utf8 $file.FullName
    $rel = Get-RelativePathSafe $vault $file.FullName
    $parsedFrontmatter = Get-Frontmatter $content
    $frontmatter = $parsedFrontmatter.Data

    $isRepositoryDoc = $file.Name -in @('SECURITY.md', 'CONTRIBUTING.md') -or $rel -match '^(\.github|docs)\\'
    $isExempt = $file.Name -in @('AGENTS.md', 'MOC.md', 'TODO.md', '.gitkeep', 'README.md') -or $rel -match '^templates\\' -or $isRepositoryDoc
    if (-not $isExempt -and -not $parsedFrontmatter.Valid -and -not (Test-HasFrontmatter $content)) {
        $missingFrontmatter += $rel
    }
    if (-not $isExempt -and $parsedFrontmatter.Errors.Count -gt 0 -and (Test-HasFrontmatter $content)) {
        foreach ($frontmatterError in @($parsedFrontmatter.Errors)) {
            $invalidMetadataValues += "$rel (frontmatter $frontmatterError)"
        }
    }

    $type = if ($frontmatter.ContainsKey('type')) { [string]$frontmatter['type'] } else { '' }
    $scope = if ($frontmatter.ContainsKey('scope')) { [string]$frontmatter['scope'] } else { '' }
    $status = if ($frontmatter.ContainsKey('status')) { [string]$frontmatter['status'] } else { '' }
    $updated = if ($frontmatter.ContainsKey('updated')) { [string]$frontmatter['updated'] } else { '' }
    $sensitivity = if ($frontmatter.ContainsKey('sensitivity')) { [string]$frontmatter['sensitivity'] } else { '' }
    $reviewAfter = if ($frontmatter.ContainsKey('review_after')) { [string]$frontmatter['review_after'] } else { '' }
    $tags = @()
    if ($frontmatter.ContainsKey('tags')) { $tags = @($frontmatter['tags']) }

    if (-not $isExempt) {
        if ($type -notin $allowedTypes) { $invalidMetadataValues += "$rel (type $type)" }
        if ($status -notin $allowedStatuses) { $invalidMetadataValues += "$rel (status $status)" }
        if ($scope -notmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$') { $invalidMetadataValues += "$rel (scope $scope)" }
    }

    if ($sensitivity -eq 'sensitive') {
        $sensitivePages += $rel
        if (-not $reviewAfter) { $sensitiveMissingReviewAfter += $rel }
        if ($status -eq 'active' -and $type -in @('note', 'project')) {
            $verificationPattern = '(?ms)^' + [regex]::Escape($verificationHeading) + '\s*$.*?(?=^## |\z)'
            $verificationSection = [regex]::Match($content, $verificationPattern)
            $verificationText = if ($verificationSection.Success) { [string]$verificationSection.Value } else { '' }
            # v2: 标签内容可以写在同一行，也可以展开为紧随其后的缩进子项；两种都算非空。
            $labelSuffix = '(?:[^\r\n]*\S|[ \t]*\r?\n(?:[ \t]*\r?\n)*[ \t]+-[ \t]*\S)'
            $hasVerificationFields = (
                $verificationText -match ('(?m)^- ' + [regex]::Escape($verificationDateLabel) + $labelSuffix) -and
                $verificationText -match ('(?m)^- ' + [regex]::Escape($currentFactLabel) + $labelSuffix) -and
                $verificationText -match ('(?m)^- ' + [regex]::Escape($liveVerificationLabel) + $labelSuffix)
            )
            if (-not $verificationSection.Success -or -not $hasVerificationFields) {
                $sensitiveMissingVerificationSection += $rel
            }
        }
    }

    if ($status -eq 'active' -and $type -in @('note', 'project')) {
        $allH2 = [regex]::Matches($content, '(?m)^##\s+[^\r\n]+\s*$')
        $currentHeadingMatch = [regex]::Match($content, '(?m)^' + [regex]::Escape($verificationHeading) + '\s*$')
        if ($currentHeadingMatch.Success -and $allH2.Count -gt 0 -and $allH2[0].Index -ne $currentHeadingMatch.Index) {
            $currentAuthorityFindings += "$rel (current-status-not-first-h2)"
        }

        $topLevelDatedHistory = [regex]::Matches($content, '(?m)^##\s+20\d{2}-\d{2}-\d{2}[^\r\n]*$')
        if ($topLevelDatedHistory.Count -gt 0) {
            $currentAuthorityFindings += "$rel (top-level-dated-history; move under history section)"
        }

        if ($currentHeadingMatch.Success) {
            $currentSectionPattern = '(?ms)^' + [regex]::Escape($verificationHeading) + '\s*$.*?(?=^## |\z)'
            $currentSectionMatch = [regex]::Match($content, $currentSectionPattern)
            $currentSectionText = if ($currentSectionMatch.Success) { [string]$currentSectionMatch.Value } else { '' }
            $verificationDateMatch = [regex]::Match($currentSectionText, '(?m)^-\s+' + [regex]::Escape($verificationDateLabel) + '\s*(20\d{2}-\d{2}-\d{2})(?:\s*[（(][^）)\r\n]*[）)])?\s*[。.]?\s*$')
            if ($verificationDateMatch.Success) {
                try {
                    $verificationDate = [datetime]::ParseExact($verificationDateMatch.Groups[1].Value, 'yyyy-MM-dd', $null)
                    foreach ($datedHeading in [regex]::Matches($content, '(?m)^#{3,6}\s+(20\d{2}-\d{2}-\d{2})[^\r\n]*$')) {
                        $eventDate = [datetime]::ParseExact($datedHeading.Groups[1].Value, 'yyyy-MM-dd', $null)
                        if ($eventDate.Date -gt $verificationDate.Date) {
                            $currentAuthorityFindings += "$rel (dated history $($eventDate.ToString('yyyy-MM-dd')) newer than verification $($verificationDate.ToString('yyyy-MM-dd')))"
                            break
                        }
                    }
                } catch { }
            }
        }
    }
    if ($reviewAfter -and $rel -notmatch '^archive\\' -and $status -notin @('done', 'archived')) {
        try {
            $reviewDate = [datetime]::ParseExact($reviewAfter, 'yyyy-MM-dd', $null)
            if ($reviewDate.Date -le $today) { $reviewDue += "$rel (review_after $reviewAfter)" }
        } catch { }
    }

    if ($updated -and -not $isExempt) {
        try {
            $date = [datetime]::ParseExact($updated, 'yyyy-MM-dd', $null)
            # v2: archive/ 是冻结历史层（只读不写，updated 按规则必须保留历史值），
            # 因此按「日期新旧」判定的 stale_by_age / updated_before_modified 对它不可满足，
            # 与上面 review_due、broken_wikilinks 的既有豁免同理。invalid_updated_dates
            # 仍照常检查——日期格式写错在任何层都是缺陷。
            if ($rel -notmatch '^archive\\') {
                if ($status -eq 'active' -and $date -lt $threshold) { $staleByAge += "$rel (updated $updated)" }
                $gitRelativePath = $rel.Replace('\', '/')
                $gitChange = if ($dirtyKnowledgePaths -contains $gitRelativePath) { $null } else { Get-GitFileChangeInfo $vault $rel }
                $modifiedDate = if ($gitChange) { $gitChange.modified.Date } else { $file.LastWriteTime.Date }
                if ((-not $gitChange -or -not $gitChange.initial_add) -and $modifiedDate -gt $date.AddDays($UpdateDriftDays).Date) {
                    $updatedBeforeModified += "$rel (updated $updated, modified $($modifiedDate.ToString('yyyy-MM-dd')))"
                }
            }
        } catch {
            $invalidUpdatedDates += "$rel (updated $updated)"
        }
    }

    if ($rel -match '^now\.md$') {
        # v2: 按单条字符数而不是总行数约束，避免把内容压成超长单行来规避行数上限。
        $entryIndex = 0
        foreach ($line in ($content -split "\r?\n")) {
            $entryIndex++
            if ($line -notmatch '^\s*-\s+\S') { continue }
            if ($line.Length -gt $NowEntryMaxChars) {
                $largeActive += "$rel line $entryIndex ($($line.Length) chars, max $NowEntryMaxChars)"
            }
        }
    }

    # v2: archive/ 是冻结历史层，其正文按写入当时的路径记录，指向已重构的旧路径不算缺陷。
    if ($rel -notmatch '^archive\\') {
        foreach ($match in [regex]::Matches($content, '\[\[([^\]]+)\]\]')) {
            $target = $match.Groups[1].Value
            if (-not (Resolve-WikiTarget $vault $target $mdFiles)) { $brokenLinks += "$rel -> [[$target]]" }
        }
    }

    if ((Test-IsRetrievalCorpusPath $rel) -and ($isExempt -or $parsedFrontmatter.Valid)) {
        $sortedTags = @($tags | ForEach-Object { [string]$_ } | Sort-Object -Unique)
        $sourceHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        foreach ($tag in $sortedTags) { Add-IndexValue $tagIndex $tag $rel }
        Add-IndexValue $scopeIndex $scope $rel
        if ($sensitivity -eq 'sensitive') { $indexedSensitivePages += $rel }
        $filesIndex += [ordered]@{
            path = $rel
            source_sha256 = $sourceHash
            type = $type
            scope = $scope
            status = $status
            updated = $updated
            tags = $sortedTags
            sensitivity = $sensitivity
            review_after = $reviewAfter
        }
        $sourceFingerprintLines += @(
            'path=' + $rel,
            'sha256=' + $sourceHash,
            'type=' + $type,
            'scope=' + $scope,
            'status=' + $status,
            'updated=' + $updated,
            'tags=' + ($sortedTags -join ','),
            'sensitivity=' + $sensitivity,
            'review_after=' + $reviewAfter
        )
    }
}

# Value-oriented hygiene is reported separately from structural health. A page
# can be perfectly formatted yet still be orphaned or contain no current
# entry; these are review candidates, not automatic deletion targets.
$allLinkedTargets = New-Object System.Collections.Generic.HashSet[string]([StringComparer]::OrdinalIgnoreCase)
foreach ($file in $mdFiles) {
    $content = Read-Utf8 $file.FullName
    foreach ($match in [regex]::Matches($content, '\[\[([^\]|#]+)')) {
        [void]$allLinkedTargets.Add($match.Groups[1].Value.Trim().Replace('\','/'))
    }
}
$valueDebt = @()
foreach ($file in ($mdFiles | Where-Object { $_.FullName -match '\\kb\\' })) {
    $rel = Get-RelativePathSafe $vault $file.FullName
    if ($rel -match '^kb[\\/](?:principle-|.*-lifecycle\.md$)') { continue }
    $content = Read-Utf8 $file.FullName
    $stem = [IO.Path]::GetFileNameWithoutExtension($rel)
    $linked = $allLinkedTargets.Contains($rel.Replace('\','/')) -or $allLinkedTargets.Contains("kb/$stem") -or $allLinkedTargets.Contains($stem)
    $hasCurrent = $content -match '(?m)^##\s+当前状态(?:与核验|和核验|与已验证基线)?'
    if (-not $linked -or (-not $hasCurrent -and $content -notmatch '(?m)^status:\s+(?:archived|done|stale)\s*$')) {
        $reasons = @()
        if (-not $linked) { $reasons += 'orphaned' }
        if (-not $hasCurrent -and $content -notmatch '(?m)^status:\s+(?:archived|done|stale)\s*$') { $reasons += 'no_current_entry' }
        $valueDebt += "$rel ($($reasons -join ', '))"
    }
}

$retrievalNoiseFiles = @(Get-ChildItem -LiteralPath $vault -Recurse -Force -File -Filter '*.md.bak-*' -ErrorAction SilentlyContinue |
    ForEach-Object { Get-RelativePathSafe $vault $_.FullName } |
    Where-Object { $_ -notmatch '^(raw\\recovery|agent\\evals)\\' } |
    Sort-Object -Unique)
$taskItems = @()
$taskItems += Get-TaskLines (Join-Path $vault 'TODO.md') 'TODO.md'
$duplicateOpenItems = @()
$taskItems | Group-Object normalized | Where-Object { $_.Count -gt 1 } | ForEach-Object {
    $duplicateOpenItems += ($_.Group | ForEach-Object { "$($_.source): $($_.text)" }) -join ' | '
}

$tasksIndexPath = Join-Path $vault 'tasks\_index.md'
$tasksIndexContent = if (Test-Path -LiteralPath $tasksIndexPath) { Read-Utf8 $tasksIndexPath } else { '' }
$unindexedTaskFiles = @()
Get-ChildItem -LiteralPath (Join-Path $vault 'tasks') -Force -File -Filter '*.md' -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -ne '_index.md' } |
    ForEach-Object {
        $relTask = Get-RelativePathSafe $vault $_.FullName
        $wikiName = [IO.Path]::GetFileNameWithoutExtension($_.Name)
        if ($tasksIndexContent -notmatch [regex]::Escape($wikiName) -and $tasksIndexContent -notmatch [regex]::Escape($relTask.Replace('\', '/'))) {
            $unindexedTaskFiles += $relTask
        }
    }

$communityPluginRegistry = Get-EnabledCommunityPlugins $vault
$integrationRequirements = @(
    [pscustomobject]@{
        name = 'Dataview dashboard'
        plugin = 'dataview'
        requiredPaths = @('agent\dashboard.md')
    },
    [pscustomobject]@{
        name = 'Templater templates'
        plugin = 'templater-obsidian'
        requiredPaths = @('templates\daily-note.md', 'templates\weekly-note.md', 'templates\monthly-note.md')
    },
    [pscustomobject]@{
        name = 'Periodic note templates'
        plugin = 'periodic-notes'
        requiredPaths = @()
    }
)
$pluginRuntimeAvailable = Test-Path -LiteralPath (Join-Path $vault '.obsidian\plugins') -PathType Container
$enabledPlugins = @()
if ($communityPluginRegistry.status -eq 'invalid') {
    $integrationFindings += 'Obsidian plugin registry is unreadable; cannot verify community plugin enablement'
} elseif ($communityPluginRegistry.status -eq 'valid') {
    $enabledPlugins = @($communityPluginRegistry.plugins)
}

foreach ($requirement in $integrationRequirements) {
    if ($enabledPlugins -notcontains $requirement.plugin) { continue }

    if ($pluginRuntimeAvailable) {
        $manifestStatus = Get-CommunityPluginManifestStatus $vault $requirement.plugin
        if ($manifestStatus -eq 'missing') {
            $integrationFindings += "$($requirement.name) plugin manifest with id '$($requirement.plugin)' is missing"
        } elseif ($manifestStatus -eq 'invalid') {
            $integrationFindings += "$($requirement.name) plugin manifest could not be read"
        }
    }

    foreach ($requiredPath in $requirement.requiredPaths) {
        if (-not (Test-Path -LiteralPath (Join-Path $vault $requiredPath))) {
            $integrationFindings += "$($requirement.name) workflow file is missing: $requiredPath"
        }
    }
}

$templateExpectations = @(
    [pscustomobject]@{ period = 'daily'; calendarKey = 'day'; path = 'templates/daily-note.md' },
    [pscustomobject]@{ period = 'weekly'; calendarKey = 'week'; path = 'templates/weekly-note.md' },
    [pscustomobject]@{ period = 'monthly'; calendarKey = 'month'; path = 'templates/monthly-note.md' }
)

$templaterSettingsPath = Join-Path $vault '.obsidian\plugins\templater\data.json'
if ($pluginRuntimeAvailable -and ($enabledPlugins -contains 'templater-obsidian')) {
    $templaterSettings = Get-JsonSettings $templaterSettingsPath
    if ($templaterSettings.status -ne 'valid') {
        $integrationFindings += "Templater settings are $($templaterSettings.status)"
    } else {
        foreach ($expectation in $templateExpectations) {
            $matches = @($templaterSettings.data.folder_templates | Where-Object {
                $_.folder -eq $expectation.period -and $_.template -eq $expectation.path
            })
            if ($matches.Count -eq 0) {
                $integrationFindings += "Templater $($expectation.period) folder mapping must reference $($expectation.path)"
            }
        }
    }
}

$periodicSettingsPath = Join-Path $vault '.obsidian\plugins\periodic-notes\data.json'
if ($pluginRuntimeAvailable -and ($enabledPlugins -contains 'periodic-notes')) {
    $periodicSettings = Get-JsonSettings $periodicSettingsPath
    if ($periodicSettings.status -ne 'valid') {
        $integrationFindings += "Periodic Notes settings are $($periodicSettings.status)"
    } else {
        $activeCalendarSet = @($periodicSettings.data.calendarSets | Where-Object {
            $_.id -eq $periodicSettings.data.activeCalendarSet
        }) | Select-Object -First 1
        if ($null -eq $activeCalendarSet) {
            $integrationFindings += 'Periodic Notes active calendar set is missing'
        } else {
            foreach ($expectation in $templateExpectations) {
                $periodConfig = $activeCalendarSet.$($expectation.calendarKey)
                if ($null -eq $periodConfig -or -not $periodConfig.enabled -or $periodConfig.templatePath -ne $expectation.path) {
                    $integrationFindings += "Periodic Notes $($expectation.period) mapping must be enabled and reference $($expectation.path)"
                }
            }
        }
    }
}
$tagIndexOut = [ordered]@{}
foreach ($key in ($tagIndex.Keys | Sort-Object)) { $tagIndexOut[$key] = @($tagIndex[$key] | Sort-Object) }
$scopeIndexOut = [ordered]@{}
foreach ($key in ($scopeIndex.Keys | Sort-Object)) { $scopeIndexOut[$key] = @($scopeIndex[$key] | Sort-Object) }
$sourceFingerprint = Get-Sha256Text ($sourceFingerprintLines -join "`n")

$index = [ordered]@{
    schema_version = 2
    algorithm_version = 'metadata-lexical-v1'
    source_fingerprint = $sourceFingerprint
    vault = $vault
    generated_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    markdown_files = @($mdFiles).Count
    indexed_files = @($filesIndex).Count
    files = @($filesIndex)
    tags = $tagIndexOut
    scopes = $scopeIndexOut
    sensitive_pages = @($indexedSensitivePages | Sort-Object)
}

$report = [ordered]@{
    schema_version = 2
    score_kind = 'structure_health'
    source_fingerprint = $sourceFingerprint
    vault = $vault
    markdown_files = @($mdFiles).Count
    stale_age_days = $StaleAgeDays
    now_entry_max_chars = $NowEntryMaxChars
    update_drift_days = $UpdateDriftDays
    missing_required = @($missingRequired)
    missing_frontmatter = @($missingFrontmatter)
    broken_wikilinks = @($brokenLinks)
    now_entry_too_long = @($largeActive)
    duplicate_todo_items = @($duplicateOpenItems)
    stale_by_age = @($staleByAge)
    sensitive_pages = @($sensitivePages | Sort-Object)
    sensitive_missing_review_after = @($sensitiveMissingReviewAfter | Sort-Object)
    sensitive_missing_verification_section = @($sensitiveMissingVerificationSection | Sort-Object)
    current_authority_findings = @($currentAuthorityFindings | Sort-Object -Unique)
    review_due = @($reviewDue)
    invalid_updated_dates = @($invalidUpdatedDates)
    invalid_metadata_values = @($invalidMetadataValues | Sort-Object)
    updated_before_modified = @($updatedBeforeModified)
    unindexed_task_files = @($unindexedTaskFiles | Sort-Object)
    integration_findings = @($integrationFindings | Sort-Object -Unique)
    retrieval_noise_files = $retrievalNoiseFiles
    value_debt_candidates = @($valueDebt)
    knowledge_worktree_changes = $knowledgeWorktreeChanges
    memory_index = Get-RelativePathSafe $vault $IndexFile
}

function Add-Penalty([int]$Current, [array]$Items, [int]$Each, [int]$Cap) {
    if (-not $Items) { return $Current }
    $penalty = [Math]::Min(@($Items).Count * $Each, $Cap)
    return $Current + $penalty
}

$penalty = 0
$penalty = Add-Penalty $penalty $missingRequired 10 30
$penalty = Add-Penalty $penalty $missingFrontmatter 3 15
$penalty = Add-Penalty $penalty $brokenLinks 5 25
$penalty = Add-Penalty $penalty $largeActive 5 10
$penalty = Add-Penalty $penalty $duplicateOpenItems 5 10
$penalty = Add-Penalty $penalty $staleByAge 2 10
$penalty = Add-Penalty $penalty $reviewDue 2 8
$penalty = Add-Penalty $penalty $sensitiveMissingReviewAfter 3 12
$penalty = Add-Penalty $penalty $sensitiveMissingVerificationSection 3 12
$penalty = Add-Penalty $penalty $currentAuthorityFindings 3 15
$penalty = Add-Penalty $penalty $invalidUpdatedDates 2 10
$penalty = Add-Penalty $penalty $invalidMetadataValues 2 10
$penalty = Add-Penalty $penalty $updatedBeforeModified 1 10
$penalty = Add-Penalty $penalty $unindexedTaskFiles 3 9
$penalty = Add-Penalty $penalty $integrationFindings 2 10
$score = [Math]::Max(0, 100 - $penalty)

$audit = [ordered]@{
    schema_version = 2
    score_kind = 'structure_health'
    source_fingerprint = $sourceFingerprint
    vault = $vault
    generated_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    score = $score
    score_scale = '0-100'
    penalty = $penalty
    dimensions = [ordered]@{
        startup_integrity = if (@($missingRequired).Count -eq 0 -and @($largeActive).Count -eq 0) { 'pass' } else { 'review' }
        metadata_integrity = if (@($missingFrontmatter).Count -eq 0 -and @($invalidUpdatedDates).Count -eq 0 -and @($invalidMetadataValues).Count -eq 0) { 'pass' } else { 'review' }
        link_integrity = if (@($brokenLinks).Count -eq 0) { 'pass' } else { 'review' }
        lifecycle = if (@($staleByAge).Count -eq 0 -and @($reviewDue).Count -eq 0) { 'pass' } else { 'review' }
        task_closure = if (@($duplicateOpenItems).Count -eq 0 -and @($unindexedTaskFiles).Count -eq 0) { 'pass' } else { 'review' }
        sensitive_memory = if (@($sensitiveMissingReviewAfter).Count -eq 0) { 'pass' } else { 'review' }
        fact_freshness = if (@($sensitiveMissingVerificationSection).Count -eq 0 -and @($currentAuthorityFindings).Count -eq 0) { 'pass' } else { 'review' }
        drift = if (@($updatedBeforeModified).Count -eq 0) { 'pass' } else { 'review' }
        integrations = if (@($integrationFindings).Count -eq 0) { 'pass' } else { 'review' }
    }
    findings = [ordered]@{
        missing_required = @($missingRequired)
        missing_frontmatter = @($missingFrontmatter)
        broken_wikilinks = @($brokenLinks)
        now_entry_too_long = @($largeActive)
        duplicate_todo_items = @($duplicateOpenItems)
        stale_by_age = @($staleByAge)
        review_due = @($reviewDue)
        sensitive_missing_review_after = @($sensitiveMissingReviewAfter | Sort-Object)
        sensitive_missing_verification_section = @($sensitiveMissingVerificationSection | Sort-Object)
        current_authority_findings = @($currentAuthorityFindings | Sort-Object -Unique)
        invalid_updated_dates = @($invalidUpdatedDates)
        invalid_metadata_values = @($invalidMetadataValues | Sort-Object)
        updated_before_modified = @($updatedBeforeModified)
        unindexed_task_files = @($unindexedTaskFiles | Sort-Object)
        integration_findings = @($integrationFindings | Sort-Object -Unique)
        retrieval_noise_files = $retrievalNoiseFiles
        value_debt_candidates = @($valueDebt)
        knowledge_worktree_changes = $knowledgeWorktreeChanges
    }
}

$indexJson = $index | ConvertTo-Json -Depth 8
$reportJson = $report | ConvertTo-Json -Depth 8
$auditJson = $audit | ConvertTo-Json -Depth 8
$writeIndex = $true
if (Test-Path -LiteralPath $IndexFile -PathType Leaf) {
    try {
        $existingIndex = Read-Utf8 $IndexFile | ConvertFrom-Json
        if ($existingIndex.source_fingerprint -eq $sourceFingerprint -and
            [int]$existingIndex.schema_version -eq 2 -and
            $existingIndex.algorithm_version -eq 'metadata-lexical-v1') {
            $writeIndex = $false
        }
    } catch { }
}
if ($writeIndex) { Write-JsonAtomic $IndexFile $indexJson }
Write-JsonAtomic $OutputFile $reportJson
Write-JsonAtomic $AuditFile $auditJson
Write-Output $reportJson
