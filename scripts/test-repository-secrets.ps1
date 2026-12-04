[CmdletBinding()]
param(
    [string]$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,
    [switch]$Staged
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$root = (Resolve-Path -LiteralPath $RepoRoot).Path
$findings = New-Object System.Collections.Generic.List[string]

$deniedPaths = @(
    '(^|/)\.omo(/|$)',
    '(^|/)\.secrets(/|$)',
    '(^|/)\.env(?:\.|$)',
    '^\.obsidian/(plugins|themes)(/|$)',
    '^raw/.+\.json$',
    '(?i)(^|/)[^/]*(credential|secret)[^/]*\.json$',
    '(?i)\.(pem|key|p12|pfx)$'
)

$secretPatterns = [ordered]@{
    private_key = '-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'
    github_token = '\bgh[pousr]_[A-Za-z0-9]{20,}\b'
    openai_key = '\bsk-(?:proj-|admin-)?[A-Za-z0-9_-]{20,}\b'
    aws_access_key = '\b(?:AKIA|ASIA|AIDA|AROA|ANPA|ANVA|AIPA)[A-Z0-9]{16}\b'
    slack_token = '\bxox[baprs]-[A-Za-z0-9-]{12,}\b'
    npm_token = '\bnpm_[A-Za-z0-9]{20,}\b'
    jwt = '\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b'
    assigned_secret = '(?i)\b(password|passwd|access[_-]?token|refresh[_-]?token|client[_-]?secret|api[_-]?key|authorization)\b\s*[:=]\s*["'']?[A-Za-z0-9._~+/-]{12,}'
}

$scanExtensions = @('.md', '.ps1', '.py', '.json', '.yaml', '.yml', '.toml', '.txt', '.js', '.ts', '.sh')
$contentAllowlist = @(
    'agent/scripts/test-memory-tools.ps1',
    'scripts/test-repository-secrets.ps1'
)

Push-Location $root
try {
    $inside = git rev-parse --is-inside-work-tree 2>$null
    if ($LASTEXITCODE -ne 0 -or $inside -ne 'true') { throw 'RepoRoot is not a Git worktree.' }

    $paths = if ($Staged) {
        @(git -c core.quotepath=false ls-files --cached)
    } else {
        @(git -c core.quotepath=false ls-files --cached --others --exclude-standard)
    }
    if ($LASTEXITCODE -ne 0) { throw 'Unable to enumerate repository files.' }

    foreach ($path in @($paths | Where-Object { $_ } | Sort-Object -Unique)) {
        $normalized = $path.Replace('\', '/')
        foreach ($pattern in $deniedPaths) {
            if ($normalized -match $pattern) {
                $findings.Add("denied_path: $normalized")
                break
            }
        }

        if ($contentAllowlist -contains $normalized) { continue }
        if ([IO.Path]::GetExtension($normalized).ToLowerInvariant() -notin $scanExtensions) { continue }

        $content = if ($Staged) {
            $stagedContent = git show ":$normalized" 2>$null
            if ($LASTEXITCODE -ne 0) { continue }
            $stagedContent -join "`n"
        } else {
            $full = Join-Path $root $path
            if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
            [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($full)).TrimStart([char]0xFEFF)
        }

        foreach ($entry in $secretPatterns.GetEnumerator()) {
            if ($content -match $entry.Value) {
                $findings.Add("$($entry.Key): $normalized")
            }
        }
    }
} finally {
    Pop-Location
}

$unique = @($findings | Sort-Object -Unique)
if ($unique.Count -gt 0) {
    $unique | ForEach-Object { [Console]::Error.WriteLine($_) }
    throw "Repository secret boundary failed with $($unique.Count) finding(s)."
}

Write-Output "SECRET CHECK PASS: $(@($paths | Sort-Object -Unique).Count) repository file(s) inspected."
