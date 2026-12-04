[CmdletBinding()]
param(
    [string]$VaultPath,
    [switch]$SkipSecrets
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if ([string]::IsNullOrWhiteSpace($VaultPath)) {
    $VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}

function Get-PowerShellHost {
    $name = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $path = Join-Path $PSHOME $name
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "PowerShell host not found: $path" }
    return $path
}

function Invoke-CheckedScript([string]$HostPath, [string]$ScriptPath, [string[]]$Arguments) {
    $hostArguments = @('-NoProfile')
    if ([IO.Path]::GetFileName($HostPath) -ieq 'powershell.exe') { $hostArguments += @('-ExecutionPolicy', 'Bypass') }
    $hostArguments += @('-File', $ScriptPath)
    $hostArguments += $Arguments
    & $HostPath @hostArguments | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "$ScriptPath failed with exit code $LASTEXITCODE" }
}

$vault = (Resolve-Path -LiteralPath $VaultPath).Path
$hostPath = Get-PowerShellHost
$temporary = Join-Path ([IO.Path]::GetTempPath()) ('codex-memory-verify-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temporary) | Out-Null

try {
    if (-not $SkipSecrets) {
        & (Join-Path $PSScriptRoot 'test-repository-secrets.ps1') -RepoRoot $vault | Write-Output
    }

    Invoke-CheckedScript $hostPath (Join-Path $vault 'agent\scripts\test-memory-tools.ps1') @()

    $healthPath = Join-Path $temporary 'health.json'
    $indexPath = Join-Path $temporary 'index.json'
    $auditPath = Join-Path $temporary 'audit.json'
    Invoke-CheckedScript $hostPath (Join-Path $vault 'agent\scripts\check-memory-health.ps1') @(
        '-VaultPath', $vault,
        '-OutputFile', $healthPath,
        '-IndexFile', $indexPath,
        '-AuditFile', $auditPath
    )

    $health = Get-Content -Raw -Encoding UTF8 $healthPath | ConvertFrom-Json
    $audit = Get-Content -Raw -Encoding UTF8 $auditPath | ConvertFrom-Json
    $healthFindings = @(
        $health.missing_required,
        $health.missing_frontmatter,
        $health.broken_wikilinks,
        $health.large_active_context,
        $health.empty_or_placeholder_ledgers,
        $health.duplicate_todo_open_loop_items,
        $health.stale_by_age,
        $health.sensitive_missing_review_after,
        $health.sensitive_missing_verification_section,
        $health.current_authority_findings,
        $health.review_due,
        $health.invalid_updated_dates,
        $health.invalid_metadata_values,
        $health.updated_before_modified,
        $health.unindexed_task_files,
        $health.integration_findings,
        $health.retrieval_noise_files
    ) | ForEach-Object { @($_) } | Where-Object { $_.Count -gt 0 }
    if (@($healthFindings).Count -gt 0) { throw 'Memory health report contains findings.' }
    if ([int]$audit.score -ne 100) { throw "Structure health score is $($audit.score), expected 100." }

    $retrievalPath = Join-Path $temporary 'retrieval.json'
    Invoke-CheckedScript $hostPath (Join-Path $vault 'agent\scripts\test-memory-retrieval.ps1') @(
        '-VaultPath', $vault,
        '-CasesFile', (Join-Path $vault 'agent\evals\retrieval-cases.json'),
        '-OutputFile', $retrievalPath
    )
    $retrieval = Get-Content -Raw -Encoding UTF8 $retrievalPath | ConvertFrom-Json
    if (-not [bool]$retrieval.passed -or @($retrieval.cases).Count -ne 40) { throw 'Retrieval regression failed.' }

    Write-Output ("VERIFY PASS: {0} Markdown files, structure {1}/100, retrieval {2}/40, Top-3 recall {3}." -f
        $health.markdown_files, $audit.score, @($retrieval.cases | Where-Object { $_.passed }).Count,
        $retrieval.metrics.overall_top3_recall)
} finally {
    if (Test-Path -LiteralPath $temporary -PathType Container) {
        Remove-Item -LiteralPath $temporary -Recurse -Force -ErrorAction SilentlyContinue
    }
}
