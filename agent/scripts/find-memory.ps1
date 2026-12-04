param(
    [string[]]$Keywords,
    [string]$VaultPath,
    [object]$TopK = 5,
    [switch]$IncludeHistory,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Stop-InputError([string]$Message) {
    [Console]::Error.WriteLine($Message)
    exit 2
}

function Read-Utf8([string]$Path) {
    return ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Path))).TrimStart([char]0xFEFF)
}

function Get-RelativePathSafe([string]$BasePath, [string]$ChildPath) {
    $baseFull = [IO.Path]::GetFullPath($BasePath).TrimEnd('\') + '\'
    $childFull = [IO.Path]::GetFullPath($ChildPath)
    if (-not $childFull.StartsWith($baseFull, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Path escapes vault: $ChildPath"
    }
    return $childFull.Substring($baseFull.Length).Replace('\', '/')
}

function Normalize-Text([string]$Value) {
    if ($null -eq $Value) { return '' }
    return $Value.Normalize([Text.NormalizationForm]::FormKC).ToLowerInvariant()
}

function Test-BalancedScalar([string]$Value) {
    $stack = New-Object System.Collections.Generic.List[char]
    $quote = [char]0
    $escaped = $false
    foreach ($character in $Value.ToCharArray()) {
        if ($escaped) { $escaped = $false; continue }
        if ($character -eq '\') {
            $escaped = $true
            continue
        }
        if ($quote -ne [char]0) {
            if ($character -eq $quote) { $quote = [char]0 }
            continue
        }
        if ($character -eq [char]0x22 -or $character -eq [char]0x27) {
            $quote = $character
            continue
        }
        if ($character -eq '[' -or $character -eq '{') {
            $stack.Add($character)
            continue
        }
        if ($character -eq ']' -or $character -eq '}') {
            if ($stack.Count -eq 0) { return $false }
            $expected = if ($character -eq ']') { '[' } else { '{' }
            if ($stack[$stack.Count - 1] -ne $expected) { return $false }
            $stack.RemoveAt($stack.Count - 1)
        }
    }
    return $quote -eq [char]0 -and $stack.Count -eq 0 -and -not $escaped
}

function ConvertFrom-StrictScalar([string]$RawValue, [ref]$ParsedValue) {
    $value = $RawValue.Trim()
    if ($value.Length -eq 0) {
        $ParsedValue.Value = @()
        return $true
    }
    if (-not (Test-BalancedScalar $value)) { return $false }
    $first = $value[0]
    $last = $value[$value.Length - 1]
    if ($first -eq [char]0x22 -or $first -eq [char]0x27) {
        if ($value.Length -lt 2 -or $last -ne $first) { return $false }
        $ParsedValue.Value = $value.Substring(1, $value.Length - 2)
        return $true
    }
    if ($last -eq [char]0x22 -or $last -eq [char]0x27) { return $false }
    if (($first -eq '[' -and $last -ne ']') -or ($first -eq '{' -and $last -ne '}')) { return $false }
    if (($last -eq ']' -and $first -ne '[') -or ($last -eq '}' -and $first -ne '{')) { return $false }
    $ParsedValue.Value = $value
    return $true
}

function ConvertFrom-StrictFrontmatter([string]$Content) {
    $match = [regex]::Match($Content, '(?s)\A---\r?\n(.*?)\r?\n---(?:\r?\n|\z)')
    if (-not $match.Success) { return $null }

    $data = @{}
    $currentKey = $null
    foreach ($line in ($match.Groups[1].Value -split '\r?\n')) {
        if ([string]::IsNullOrWhiteSpace($line) -or $line -match '^\s*#') { continue }
        $pair = [regex]::Match($line, '^([A-Za-z][A-Za-z0-9_-]*):\s*(.*)$')
        if ($pair.Success) {
            $key = $pair.Groups[1].Value
            if ($data.ContainsKey($key)) { return $null }
            $parsedValue = $null
            if (-not (ConvertFrom-StrictScalar $pair.Groups[2].Value ([ref]$parsedValue))) { return $null }
            $data[$key] = $parsedValue
            $currentKey = $key
            continue
        }
        $item = [regex]::Match($line, '^  -\s+(.+?)\s*$')
        if ($item.Success -and $null -ne $currentKey -and $data[$currentKey] -is [System.Collections.IList]) {
            $itemValue = $null
            if (-not (ConvertFrom-StrictScalar $item.Groups[1].Value ([ref]$itemValue)) -or $itemValue -is [System.Collections.IList]) { return $null }
            $data[$currentKey] += [string]$itemValue
            continue
        }
        return $null
    }
    return [pscustomobject]@{ Data = $data; BodyStart = $match.Length }
}

function Get-StringValues([hashtable]$Data, [string]$Key) {
    if (-not $Data.ContainsKey($Key)) { return @() }
    if ($Data[$Key] -is [System.Collections.IList]) { return @($Data[$Key] | ForEach-Object { [string]$_ }) }
    $value = [string]$Data[$Key]
    if ($value -match '^\[(.*)\]$') {
        return @($matches[1] -split ',' | ForEach-Object { $_.Trim().Trim('"', "'") } | Where-Object { $_ })
    }
    return @($value)
}

function Get-Sections([string]$Body) {
    $sections = New-Object System.Collections.Generic.List[object]
    $headingMatches = [regex]::Matches($Body, '(?m)^(#{1,6})\s+(.+?)\s*$')
    if ($headingMatches.Count -eq 0) {
        $sections.Add([pscustomobject]@{ Heading = ''; Level = 0; Text = $Body; Kind = 'body' })
        return @($sections | ForEach-Object { $_ })
    }

    for ($index = 0; $index -lt $headingMatches.Count; $index++) {
        $heading = $headingMatches[$index].Groups[2].Value.Trim()
        $start = $headingMatches[$index].Index + $headingMatches[$index].Length
        $end = if ($index + 1 -lt $headingMatches.Count) { $headingMatches[$index + 1].Index } else { $Body.Length }
        $normalized = Normalize-Text $heading
        $kind = 'body'
        if ($normalized -match '^(?:current status|current status and verification|\u5f53\u524d\u72b6\u6001|\u5f53\u524d\u72b6\u6001\u4e0e\u6838\u9a8c|\u5f53\u524d\u4e8b\u5b9e)$') { $kind = 'current' }
        if ($normalized -match '^(?:history|changelog|completed|\u5386\u53f2|\u5386\u53f2\u8bb0\u5f55|\u53d8\u66f4\u8bb0\u5f55|\u64cd\u4f5c\u8bb0\u5f55|\u5df2\u5b8c\u6210)$' -or $normalized -match '^\d{4}-\d{2}-\d{2}(?:\s|$)') { $kind = 'history' }
        $sections.Add([pscustomobject]@{
            Heading = $heading
            Level = $headingMatches[$index].Groups[1].Value.Length
            Text = $Body.Substring($start, $end - $start).Trim()
            Kind = $kind
        })
    }
    return @($sections | ForEach-Object { $_ })
}

function Get-MatchedKeywords([string]$Text, [string[]]$NormalizedKeywords) {
    $normalized = Normalize-Text $Text
    return @($NormalizedKeywords | Where-Object { $normalized.Contains($_) })
}

function Protect-Snippet([string]$Text) {
    if ($null -eq $Text) { return '' }
    $safe = $Text -replace '(?is)-----BEGIN [^-]+-----.*?-----END [^-]+-----', '[REDACTED PEM]'
    $safe = $safe -replace '(?i)\bBearer\s+[A-Za-z0-9._~+/-]+=*', 'Bearer [REDACTED]'
    $safe = $safe -replace '\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b', '[REDACTED JWT]'
    $safe = $safe -replace '\b(?:AKIA|ASIA|AIDA|AROA|ANPA|ANVA|AIPA)[A-Z0-9]{16}\b', '[REDACTED AWS ACCESS KEY]'
    $safe = $safe -replace '\b(?:gh[pousr])_[A-Za-z0-9]{20,}\b', '[REDACTED GITHUB TOKEN]'
    $safe = $safe -replace '\bxox[baprs]-[A-Za-z0-9-]{12,}\b', '[REDACTED SLACK TOKEN]'
    $safe = $safe -replace '\bnpm_[A-Za-z0-9]{20,}\b', '[REDACTED NPM TOKEN]'
    $safe = $safe -replace '\bsk_(?:live|test)_[A-Za-z0-9]{16,}\b', '[REDACTED STRIPE KEY]'
    $safe = $safe -replace '(?i)\b(password|passwd|token|secret|api[_-]?key|authorization)\b\s*[:=]\s*[^\s,;]+', '$1=[REDACTED]'
    # 高熵兜底：长 base64/hex 串打码。排除 slug 形态（3 段以上连字符分隔），
    # 否则 `2026-07-10-copilot-removal-content-rules` 这类日期化文件名会被误判为密钥。
    if ($safe -notmatch '^(?:[A-Za-z0-9._-]+/)+[A-Za-z0-9._-]+\.md$') {
        $safe = $safe -replace '\b(?=[A-Za-z0-9+/=_-]{32,}\b)(?=[A-Za-z0-9+/=_-]*[A-Za-z])(?=[A-Za-z0-9+/=_-]*\d)(?![A-Za-z0-9+/=_]*(?:-[A-Za-z0-9]+){3,}\b)[A-Za-z0-9+/=_-]+', '[REDACTED HIGH-ENTROPY]'
    }
    $safe = ($safe -replace '\s+', ' ').Trim()
    if ($safe.Length -gt 240) { $safe = $safe.Substring(0, 237) + '...' }
    return $safe
}

function Protect-MetadataValue([object]$Value) {
    if ($Value -is [System.Collections.IList]) {
        return @($Value | ForEach-Object { Protect-Snippet ([string]$_) })
    }
    return Protect-Snippet ([string]$Value)
}

function Compare-Result([object]$Left, [object]$Right) {
    $ascending = @('Tier')
    # UpdatedTicks 放在全部匹配字段与 Tier 之后，只作平局裁决：
    # 近期更新不应压倒匹配质量，否则当天改过的 sensitive 页会挤掉真正命中的页面。
    $descending = @('NonHistoryCoverage', 'PathTitleMatches', 'ScopeTagMatches', 'CurrentMatches', 'HeadingMatches', 'BodyMatches', 'HistoryMatches', 'ActiveRank', 'Tier', 'UpdatedTicks')
    foreach ($name in $ascending) {
        if ($Left.$name -lt $Right.$name) { return -1 }
        if ($Left.$name -gt $Right.$name) { return 1 }
    }
    foreach ($name in $descending) {
        if ($Left.$name -gt $Right.$name) { return -1 }
        if ($Left.$name -lt $Right.$name) { return 1 }
    }
    return [StringComparer]::Ordinal.Compare([string]$Left.Path, [string]$Right.Path)
}

function Sort-Results([object[]]$Items) {
    $sorted = New-Object System.Collections.Generic.List[object]
    foreach ($item in $Items) {
        $insertAt = $sorted.Count
        for ($index = 0; $index -lt $sorted.Count; $index++) {
            if ((Compare-Result $item $sorted[$index]) -lt 0) { $insertAt = $index; break }
        }
        $sorted.Insert($insertAt, $item)
    }
    return @($sorted | ForEach-Object { $_ })
}

try {
    if ($null -eq $Keywords -or @($Keywords).Count -eq 0) { Stop-InputError 'Keywords must contain at least one value.' }
    if ([string]::IsNullOrWhiteSpace($VaultPath)) { Stop-InputError 'VaultPath is required.' }
    $topKValue = 0
    if (-not [int]::TryParse([string]$TopK, [Globalization.NumberStyles]::None, [Globalization.CultureInfo]::InvariantCulture, [ref]$topKValue) -or $topKValue -lt 1 -or $topKValue -gt 100) {
        Stop-InputError 'TopK must be an integer between 1 and 100.'
    }
    if ($VaultPath.Contains('"')) { Stop-InputError 'VaultPath must not contain a double quote.' }
    if (-not (Test-Path -LiteralPath $VaultPath -PathType Container)) { Stop-InputError 'VaultPath must identify an existing directory.' }
    $vault = (Resolve-Path -LiteralPath $VaultPath).Path

    $normalizedKeywords = @($Keywords | ForEach-Object { ([string]$_) -split ',' } | ForEach-Object {
        $value = (Normalize-Text ([string]$_)).Trim()
        if ($value) { $value }
    } | Sort-Object -Unique)
    if ($normalizedKeywords.Count -eq 0) { Stop-InputError 'Keywords must contain non-whitespace values.' }
    foreach ($keyword in $normalizedKeywords) {
        if ($keyword -match '(?i)\bbearer\s+\S+|\b(password|passwd|token|secret|api[_-]?key)\b\s*[:=]\s*\S+' -or
            $keyword -match '\beyJ[A-Za-z0-9_-]{8,}\.' -or
            $keyword -match '\b(?:AKIA|ASIA|AIDA|AROA|ANPA|ANVA|AIPA)[A-Z0-9]{16}\b' -or
            $keyword -match '\b(?:gh[pousr])_[A-Za-z0-9]{20,}\b' -or
            $keyword -match '\bxox[baprs]-[A-Za-z0-9-]{12,}\b' -or
            $keyword -match '\bnpm_[A-Za-z0-9]{20,}\b' -or
            $keyword -match '\bsk_(?:live|test)_[A-Za-z0-9]{16,}\b' -or
            $keyword -match '\b(?=[A-Za-z0-9+/=_-]{32,}\b)(?=[A-Za-z0-9+/=_-]*[A-Za-z])(?=[A-Za-z0-9+/=_-]*\d)[A-Za-z0-9+/=_-]+') {
            Stop-InputError 'Keywords must not contain secret-like values.'
        }
    }

    $diagnostics = New-Object System.Collections.Generic.List[object]
    $candidates = New-Object System.Collections.Generic.List[object]
    $rootNames = @('AGENTS.md', 'MOC.md', 'TODO.md', 'now.md', 'user.md')
    $files = Get-ChildItem -LiteralPath $vault -Recurse -Force -File |
        Where-Object { $_.Name -like '*.md' -and $_.Name -notlike '*.md.bak-*' } |
        Sort-Object FullName

    foreach ($file in $files) {
        $relative = Get-RelativePathSafe $vault $file.FullName
        $segments = $relative -split '/'
        $isRoot = $segments.Count -eq 1 -and $rootNames -contains $relative
        $top = $segments[0].ToLowerInvariant()
        $allowedTop = @('kb', 'agent', 'tasks', 'references', 'archive')
        if (-not $isRoot -and $allowedTop -notcontains $top) { continue }
        if ($relative -match '^(?i)agent/evals/') { continue }
        # v2: archive/ 是冻结历史层，只在显式请求历史时进入候选。
        $isOps = $relative -match '^(?i)archive/'
        if ($isOps -and -not $IncludeHistory) { continue }

        $content = Read-Utf8 $file.FullName
        $metadata = @{}
        $body = $content
        $parsed = ConvertFrom-StrictFrontmatter $content
        if ($isRoot) {
            if ($null -ne $parsed) {
                $metadata = $parsed.Data
                $body = $content.Substring($parsed.BodyStart)
            } else {
                $metadata['status'] = 'active'
                $metadata['sensitivity'] = 'internal'
            }
        } else {
            if ($null -eq $parsed) {
                $diagnostics.Add([pscustomobject]@{ path = Protect-Snippet $relative; issue = 'invalid_or_missing_frontmatter' })
                continue
            }
            $metadata = $parsed.Data
            $body = $content.Substring($parsed.BodyStart)
            if (-not $metadata.ContainsKey('status')) {
                $diagnostics.Add([pscustomobject]@{ path = Protect-Snippet $relative; issue = 'missing_status' })
                continue
            }
        }

        $status = Normalize-Text ([string]$metadata['status'])
        if (@('active', 'draft', 'paused', 'done', 'archived', 'stale') -notcontains $status) {
            $diagnostics.Add([pscustomobject]@{ path = Protect-Snippet $relative; issue = 'invalid_status' })
            continue
        }
        if ($status -eq 'draft') { continue }
        if ($status -ne 'active' -and -not $IncludeHistory) { continue }

        $sections = @(Get-Sections $body)
        $titleSection = @($sections | Where-Object { $_.Level -eq 1 } | Select-Object -First 1)
        $title = if ($titleSection.Count -gt 0) { $titleSection[0].Heading } else { [IO.Path]::GetFileNameWithoutExtension($relative) }
        $pathTitleTerms = @(Get-MatchedKeywords ($relative + "`n" + $title) $normalizedKeywords)
        $scopeTags = @((Get-StringValues $metadata 'scope') + (Get-StringValues $metadata 'tags')) -join "`n"
        $scopeTagTerms = @(Get-MatchedKeywords $scopeTags $normalizedKeywords)
        $currentTerms = New-Object System.Collections.Generic.List[string]
        $headingTerms = New-Object System.Collections.Generic.List[string]
        $bodyTerms = New-Object System.Collections.Generic.List[string]
        $historyTerms = New-Object System.Collections.Generic.List[string]
        $bestSection = $null
        $bestSectionCount = -1
        $bestSectionPriority = -1

        foreach ($section in $sections) {
            $headingHits = @(Get-MatchedKeywords $section.Heading $normalizedKeywords)
            $textHits = @(Get-MatchedKeywords $section.Text $normalizedKeywords)
            $allHits = @($headingHits + $textHits | Sort-Object -Unique)
            if ($section.Kind -eq 'history') {
                foreach ($hit in $allHits) { if (-not $historyTerms.Contains($hit)) { $historyTerms.Add($hit) } }
                $priority = 0
            } elseif ($section.Kind -eq 'current') {
                foreach ($hit in $allHits) { if (-not $currentTerms.Contains($hit)) { $currentTerms.Add($hit) } }
                foreach ($hit in $headingHits) { if (-not $headingTerms.Contains($hit)) { $headingTerms.Add($hit) } }
                foreach ($hit in $textHits) { if (-not $bodyTerms.Contains($hit)) { $bodyTerms.Add($hit) } }
                $priority = 3
            } else {
                foreach ($hit in $headingHits) { if (-not $headingTerms.Contains($hit)) { $headingTerms.Add($hit) } }
                foreach ($hit in $textHits) { if (-not $bodyTerms.Contains($hit)) { $bodyTerms.Add($hit) } }
                $priority = 2
            }
            if ($allHits.Count -gt $bestSectionCount -or ($allHits.Count -eq $bestSectionCount -and $priority -gt $bestSectionPriority)) {
                $bestSection = $section
                $bestSectionCount = $allHits.Count
                $bestSectionPriority = $priority
            }
        }

        $nonHistoryTerms = @($pathTitleTerms + $scopeTagTerms + @($currentTerms) + @($headingTerms) + @($bodyTerms) | Sort-Object -Unique)
        $allTerms = @($nonHistoryTerms + @($historyTerms) | Sort-Object -Unique)
        if ($allTerms.Count -eq 0) { continue }
        if ($nonHistoryTerms.Count -eq 0 -and -not $IncludeHistory) { continue }

        $updated = [datetime]::MinValue
        $updatedText = ''
        if ($metadata.ContainsKey('updated')) {
            $updatedText = [string]$metadata['updated']
            if (-not [datetime]::TryParseExact($updatedText, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$updated)) {
                $updated = [datetime]::MinValue
                $diagnostics.Add([pscustomobject]@{ path = Protect-Snippet $relative; issue = 'invalid_updated' })
            }
        } elseif (-not $isRoot) {
            $diagnostics.Add([pscustomobject]@{ path = Protect-Snippet $relative; issue = 'missing_updated' })
        }

        $sensitivity = if ($metadata.ContainsKey('sensitivity')) { Normalize-Text ([string]$metadata['sensitivity']) } else { '' }
        $isSensitivityKnown = @('public', 'internal', 'sensitive') -contains $sensitivity
        $isSensitive = -not $isSensitivityKnown -or $sensitivity -eq 'sensitive'
        if (-not $metadata.ContainsKey('sensitivity')) {
            $diagnostics.Add([pscustomobject]@{ path = Protect-Snippet $relative; issue = 'missing_sensitivity_treated_as_sensitive' })
        } elseif (-not $isSensitivityKnown) {
            $diagnostics.Add([pscustomobject]@{ path = Protect-Snippet $relative; issue = 'invalid_sensitivity_treated_as_sensitive' })
        }
        $snippet = if ($isSensitive) { '[sensitive content omitted]' } elseif ($null -ne $bestSection) { Protect-Snippet $bestSection.Text } else { '' }
        $safeMetadata = [ordered]@{}
        $safeMetadata['status'] = $status
        $safeMetadata['sensitivity'] = if ($isSensitive) { 'sensitive' } else { $sensitivity }
        if (-not $isSensitive) {
            foreach ($key in @('tags', 'scope')) {
                if ($metadata.ContainsKey($key)) { $safeMetadata[$key] = Protect-MetadataValue $metadata[$key] }
            }
        }
        foreach ($key in @('updated', 'review_after')) {
            if ($metadata.ContainsKey($key)) {
                $dateValue = [string]$metadata[$key]
                $parsedDate = [datetime]::MinValue
                if ([datetime]::TryParseExact($dateValue, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsedDate)) {
                    $safeMetadata[$key] = $dateValue
                }
            }
        }

        $safeTitle = if ($isSensitive) { '[sensitive title omitted]' } else { Protect-Snippet $title }
        $safeSection = if ($isSensitive) { '[sensitive section omitted]' } elseif ($null -ne $bestSection) { Protect-Snippet $bestSection.Heading } else { '' }
        $safeMatchedTerms = @()
        for ($termIndex = 0; $termIndex -lt $allTerms.Count; $termIndex++) { $safeMatchedTerms += ('keyword_' + ($termIndex + 1)) }

        $tier = if ($isOps -or $status -ne 'active' -or $nonHistoryTerms.Count -eq 0) { 1 } else { 0 }
        $score = ($nonHistoryTerms.Count * 1000) + ($pathTitleTerms.Count * 200) + ($scopeTagTerms.Count * 100) + ($currentTerms.Count * 50) + ($headingTerms.Count * 20) + ($bodyTerms.Count * 10) + $historyTerms.Count
        $candidates.Add([pscustomobject]@{
            Path = $relative; Title = $safeTitle; Tier = $tier; NonHistoryCoverage = $nonHistoryTerms.Count
            PathTitleMatches = $pathTitleTerms.Count; ScopeTagMatches = $scopeTagTerms.Count
            CurrentMatches = $currentTerms.Count; HeadingMatches = $headingTerms.Count; BodyMatches = $bodyTerms.Count
            HistoryMatches = $historyTerms.Count; ActiveRank = if ($status -eq 'active') { 1 } else { 0 }
            UpdatedTicks = $updated.Ticks; Score = $score; MatchedTerms = $safeMatchedTerms
            Section = $safeSection
            Snippet = $snippet; Metadata = $safeMetadata; Historical = ($tier -eq 1)
        })
    }

    $candidateArray = @($candidates | ForEach-Object { $_ })
    $sorted = @(Sort-Results $candidateArray) | Select-Object -First $topKValue
    $results = @($sorted | ForEach-Object {
        [ordered]@{
            path = Protect-Snippet $_.Path
            title = $_.Title
            score = $_.Score
            matched_terms = @($_.MatchedTerms)
            section = $_.Section
            snippet = $_.Snippet
            historical = $_.Historical
            metadata = $_.Metadata
        }
    })
    $output = [ordered]@{
        schema_version = 1
        mode = if ($IncludeHistory) { 'current_then_history' } else { 'current_only' }
        result_count = $results.Count
        results = $results
        diagnostics = @($diagnostics | Sort-Object path, issue)
    }
    if ($Json) {
        Write-Output ($output | ConvertTo-Json -Depth 8)
    } else {
        if ($results.Count -eq 0) { Write-Output 'No memory matches.' }
        foreach ($result in $results) {
            Write-Output ("{0}  score={1}  section={2}" -f $result.path, $result.score, $result.section)
            Write-Output ("  {0}" -f $result.snippet)
        }
        foreach ($diagnostic in $output.diagnostics) {
            [Console]::Error.WriteLine(("diagnostic: {0}: {1}" -f $diagnostic.path, $diagnostic.issue))
        }
    }
    exit 0
} catch {
    [Console]::Error.WriteLine("find-memory failed: $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)")
    exit 2
}
