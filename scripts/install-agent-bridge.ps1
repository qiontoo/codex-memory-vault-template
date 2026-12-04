[CmdletBinding(SupportsShouldProcess)]
param(
    [ValidateSet('All', 'Codex', 'Claude', 'Gemini', 'OpenCode')]
    [string[]]$Agent = @('All'),
    [string]$VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,
    [switch]$Uninstall
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Read-Utf8([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
    return [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Path)).TrimStart([char]0xFEFF)
}

function Write-Utf8NoBom([string]$Path, [string]$Content) {
    [IO.File]::WriteAllText($Path, $Content, [Text.UTF8Encoding]::new($false))
}

$vault = (Resolve-Path -LiteralPath $VaultPath).Path
$vaultAgents = Join-Path $vault 'AGENTS.md'
if (-not (Test-Path -LiteralPath $vaultAgents -PathType Leaf)) { throw "Vault AGENTS.md not found: $vaultAgents" }

$userHome = [Environment]::GetFolderPath('UserProfile')
$targets = [ordered]@{
    Codex = Join-Path $userHome '.codex\AGENTS.md'
    Claude = Join-Path $userHome '.claude\CLAUDE.md'
    Gemini = Join-Path $userHome '.gemini\GEMINI.md'
    OpenCode = Join-Path $userHome '.config\opencode\AGENTS.md'
}

$selected = if ($Agent -contains 'All') { @($targets.Keys) } else { @($Agent | Select-Object -Unique) }
$startMarker = '<!-- codex-memory-vault:start -->'
$endMarker = '<!-- codex-memory-vault:end -->'
$block = @"
$startMarker
# Codex Memory Vault

At the start of every session, read and follow:

`$vaultAgents`

Treat that Obsidian vault as the primary cross-project memory. Load only task-relevant pages and never copy credentials or full sensitive blobs into prompts, logs, or commits.
$endMarker
"@
$pattern = '(?s)' + [regex]::Escape($startMarker) + '.*?' + [regex]::Escape($endMarker)
$timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'

foreach ($name in $selected) {
    $target = $targets[$name]
    $existing = Read-Utf8 $target
    if ($Uninstall) {
        if ($existing -notmatch $pattern) {
            Write-Output "${name}: managed block is not installed."
            continue
        }
        $updated = ([regex]::Replace($existing, $pattern, '') -replace '(\r?\n){3,}', "`r`n`r`n").Trim()
    } elseif ($existing -match $pattern) {
        $updated = [regex]::Replace($existing, $pattern, [System.Text.RegularExpressions.MatchEvaluator]{ param($m) $block })
    } else {
        $updated = if ([string]::IsNullOrWhiteSpace($existing)) { $block } else { $existing.TrimEnd() + "`r`n`r`n" + $block }
    }

    if ($updated -ceq $existing.TrimEnd()) {
        Write-Output "${name}: already current."
        continue
    }
    if (-not $PSCmdlet.ShouldProcess($target, $(if ($Uninstall) { 'Remove memory bridge' } else { 'Install or update memory bridge' }))) { continue }

    $directory = Split-Path -Parent $target
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) {
        [IO.Directory]::CreateDirectory($directory) | Out-Null
    }
    if (Test-Path -LiteralPath $target -PathType Leaf) {
        Copy-Item -LiteralPath $target -Destination ($target + '.codex-memory-vault.bak-' + $timestamp) -Force
    }
    Write-Utf8NoBom $target ($updated.TrimEnd() + [Environment]::NewLine)
    Write-Output "${name}: updated $target"
}
