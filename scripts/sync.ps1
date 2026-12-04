[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string]$Message,
    [string]$Remote = 'origin',
    [string]$Branch = 'main',
    [switch]$SkipVerify,
    [switch]$NoPush
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Invoke-Git([string[]]$Arguments) {
    & git -C $root @Arguments
    if ($LASTEXITCODE -ne 0) { throw "git $($Arguments -join ' ') failed with exit code $LASTEXITCODE" }
}

function Invoke-StagedPreflight {
    Invoke-Git @('add', '-A')
    & (Join-Path $PSScriptRoot 'test-repository-secrets.ps1') -RepoRoot $root -Staged
    if ($LASTEXITCODE -ne 0) { throw "Staged secret boundary failed with exit code $LASTEXITCODE" }
    Invoke-Git @('diff', '--cached', '--check')
}

if ((git -C $root rev-parse --is-inside-work-tree 2>$null) -ne 'true') { throw 'Vault is not a Git worktree.' }
if ((git -C $root branch --show-current).Trim() -ne $Branch) { throw "Switch to branch '$Branch' before synchronizing." }
git -C $root remote get-url $Remote 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Git remote '$Remote' is not configured." }

Invoke-StagedPreflight
if (-not $SkipVerify) { & (Join-Path $PSScriptRoot 'verify.ps1') -VaultPath $root }

Invoke-Git @('fetch', $Remote, $Branch)
Invoke-Git @('pull', '--rebase', '--autostash', $Remote, $Branch)
Invoke-StagedPreflight

git -C $root diff --cached --quiet
if ($LASTEXITCODE -eq 0) {
    Write-Output 'No changes to synchronize.'
    exit 0
}
if ($LASTEXITCODE -ne 1) { throw 'Unable to inspect staged changes.' }

Invoke-Git @('commit', '-m', $Message)
if (-not $NoPush) { Invoke-Git @('push', $Remote, $Branch) }
Write-Output $(if ($NoPush) { 'Local commit created.' } else { 'Synchronization complete.' })
