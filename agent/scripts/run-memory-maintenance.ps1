param(
    [string]$VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [string]$HealthScript = (Join-Path $PSScriptRoot 'check-memory-health.ps1'),
    [string]$RetrievalScript = (Join-Path $PSScriptRoot 'test-memory-retrieval.ps1'),
    [string]$CasesFile,
    [string]$MaintenanceFile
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
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        } else {
            [IO.File]::Move($temporaryPath, $Path)
        }
    } finally {
        if (Test-Path -LiteralPath $temporaryPath -PathType Leaf) {
            Remove-Item -LiteralPath $temporaryPath -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -LiteralPath $backupPath -PathType Leaf) {
            Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
        }
    }
}

function Get-IsoUtcNow() {
    return (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
}

function Get-HostPath() {
    $hostName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $candidate = Join-Path $PSHOME $hostName
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        throw "PowerShell host is missing: $candidate"
    }
    return $candidate
}

function Get-ReportInfo([string]$Path) {
    $info = [ordered]@{ path = $Path; generated_at = $null; readable = $false }
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $info }
    try {
        $document = Read-Utf8 $Path | ConvertFrom-Json
        if ($null -ne $document.generated_at -and [string]$document.generated_at) {
            if ($document.generated_at -is [datetime]) {
                $info.generated_at = ([datetime]$document.generated_at).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
            } else {
                $info.generated_at = [string]$document.generated_at
            }
        } else {
            $info.generated_at = [IO.File]::GetLastWriteTimeUtc($Path).ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
        }
        $info.readable = $true
    } catch { }
    return $info
}

function Get-DirtySnapshot([string]$Vault) {
    $startedAt = Get-IsoUtcNow
    $result = [ordered]@{
        name = 'dirty_snapshot'
        started_at = $startedAt
        finished_at = $null
        exit_code = 0
        status = 'unavailable'
        paths = @()
        detail = $null
    }
    try {
        $git = Get-Command git -ErrorAction SilentlyContinue
        if ($null -eq $git) {
            $result.detail = 'git executable is unavailable'
            return [pscustomobject]$result
        }
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $inside = @(& $git.Source -c core.safecrlf=false -c core.quotePath=false -C $Vault rev-parse --is-inside-work-tree 2>$null)
        $insideExitCode = [int]$LASTEXITCODE
        $ErrorActionPreference = $previousErrorActionPreference
        if ($insideExitCode -ne 0 -or (@($inside).Count -eq 0) -or ([string]$inside[0]).Trim() -ne 'true') {
            $result.detail = 'vault is not a git worktree'
            return [pscustomobject]$result
        }
        $previousErrorActionPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        $statusLines = @(& $git.Source -c core.safecrlf=false -c core.quotePath=false -C $Vault status --short --untracked-files=all 2>$null)
        $statusExitCode = [int]$LASTEXITCODE
        $ErrorActionPreference = $previousErrorActionPreference
        if ($statusExitCode -ne 0) {
            $result.detail = 'git status is unavailable'
            return [pscustomobject]$result
        }
        $paths = New-Object System.Collections.Generic.List[string]
        foreach ($line in $statusLines) {
            if ([string]::IsNullOrWhiteSpace([string]$line)) { continue }
            $raw = ([string]$line).Substring([Math]::Min(3, ([string]$line).Length)).Trim()
            if ($raw -match ' -> ') { $raw = $raw.Split(' -> ')[-1] }
            if ($raw) { $paths.Add($raw.Replace('\', '/')) }
        }
        $result.status = if ($paths.Count -gt 0) { 'dirty' } else { 'clean' }
        $result.paths = @($paths | Sort-Object -Unique)
    } catch {
        $result.exit_code = 1
        $result.detail = $_.Exception.Message
    } finally {
        $result.finished_at = Get-IsoUtcNow
    }
    return [pscustomobject]$result
}

function Invoke-ChildStage(
    [string]$Name,
    [string]$HostPath,
    [string]$ScriptPath,
    [string[]]$Arguments,
    [string]$StdoutPath,
    [string]$StderrPath,
    [string[]]$ReportPaths
) {
    $startedAt = Get-IsoUtcNow
    $result = [ordered]@{
        name = $Name
        started_at = $startedAt
        finished_at = $null
        exit_code = 2
        reports = @()
        error = $null
    }
    try {
        if (-not (Test-Path -LiteralPath $ScriptPath -PathType Leaf)) {
            throw "script is missing: $ScriptPath"
        }
        & $HostPath @Arguments 1> $StdoutPath 2> $StderrPath
        $result.exit_code = [int]$LASTEXITCODE
        $result.reports = @($ReportPaths | ForEach-Object { Get-ReportInfo $_ })
        if ($result.exit_code -eq 0 -and @($result.reports | Where-Object { -not $_.readable }).Count -gt 0) {
            $result.exit_code = 2
            $result.error = 'stage completed without parseable report'
        }
    } catch {
        $result.error = $_.Exception.Message
    } finally {
        $result.finished_at = Get-IsoUtcNow
    }
    return [pscustomobject]$result
}

try {
    if ([string]::IsNullOrWhiteSpace($VaultPath)) { throw 'VaultPath is required.' }
    if ($VaultPath.Contains('"')) { throw 'VaultPath must not contain a double quote.' }
    if (-not (Test-Path -LiteralPath $VaultPath -PathType Container)) { throw 'VaultPath must identify an existing directory.' }
    $vault = (Resolve-Path -LiteralPath $VaultPath).Path
    if ($vault.Contains('"')) { throw 'Resolved VaultPath must not contain a double quote.' }
    foreach ($path in @($HealthScript, $RetrievalScript)) {
        if ([string]::IsNullOrWhiteSpace($path) -or $path.Contains('"')) { throw 'Script paths must be non-empty and must not contain double quotes.' }
    }
    $HealthScript = (Resolve-Path -LiteralPath $HealthScript).Path
    $RetrievalScript = (Resolve-Path -LiteralPath $RetrievalScript).Path
    if (-not $CasesFile) { $CasesFile = Join-Path $vault 'agent\evals\retrieval-cases.json' }
    if (-not $MaintenanceFile) { $MaintenanceFile = Join-Path $vault 'agent\last-maintenance.json' }
    if ($CasesFile.Contains('"') -or $MaintenanceFile.Contains('"')) { throw 'Output and fixture paths must not contain double quotes.' }
    $CasesFile = [IO.Path]::GetFullPath($CasesFile)
    $MaintenanceFile = [IO.Path]::GetFullPath($MaintenanceFile)
    if (-not (Test-Path -LiteralPath $CasesFile -PathType Leaf)) { throw "CasesFile does not exist: $CasesFile" }
    if ([IO.Path]::GetFullPath($MaintenanceFile).StartsWith([IO.Path]::GetFullPath($vault).TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase) -eq $false) {
        throw 'MaintenanceFile must be inside VaultPath.'
    }

    $runId = [guid]::NewGuid().ToString('N')
    $startedAt = Get-IsoUtcNow
    $tempDirectory = Join-Path ([IO.Path]::GetTempPath()) ('codex-memory-maintenance-' + $runId)
    [IO.Directory]::CreateDirectory($tempDirectory) | Out-Null
    $healthReport = Join-Path $vault 'agent\last-health.json'
    $auditReport = Join-Path $vault 'agent\audit-score.json'
    $indexReport = Join-Path $vault 'agent\memory-index.json'
    $retrievalReport = Join-Path $vault 'agent\memory-eval-results.json'
    $stages = New-Object System.Collections.Generic.List[object]
    $overallCode = 0
    $topLevelError = $null
    try {
        $dirty = Get-DirtySnapshot $vault
        $stages.Add($dirty)
        if ($dirty.exit_code -ne 0) { $overallCode = 1 }

        $hostPath = Get-HostPath
        $healthStdout = Join-Path $tempDirectory 'health.stdout.txt'
        $healthStderr = Join-Path $tempDirectory 'health.stderr.txt'
        $healthArgs = @('-NoProfile')
        if ([IO.Path]::GetFileName($hostPath) -ieq 'powershell.exe') { $healthArgs += @('-ExecutionPolicy', 'Bypass') }
        $healthArgs += @('-File', $HealthScript, '-VaultPath', $vault)
        $healthStage = Invoke-ChildStage 'health' $hostPath $HealthScript $healthArgs $healthStdout $healthStderr @($healthReport, $auditReport, $indexReport)
        $stages.Add($healthStage)
        if ($healthStage.exit_code -eq 2) { $overallCode = 2 } elseif ($healthStage.exit_code -ne 0 -and $overallCode -eq 0) { $overallCode = 1 }

        $evalStdout = Join-Path $tempDirectory 'retrieval.stdout.txt'
        $evalStderr = Join-Path $tempDirectory 'retrieval.stderr.txt'
        $evalArgs = @('-NoProfile')
        if ([IO.Path]::GetFileName($hostPath) -ieq 'powershell.exe') { $evalArgs += @('-ExecutionPolicy', 'Bypass') }
        $evalArgs += @('-File', $RetrievalScript, '-VaultPath', $vault, '-CasesFile', $CasesFile, '-OutputFile', $retrievalReport)
        $evalStage = Invoke-ChildStage 'retrieval_evaluation' $hostPath $RetrievalScript $evalArgs $evalStdout $evalStderr @($retrievalReport)
        $stages.Add($evalStage)
        if ($evalStage.exit_code -eq 2) { $overallCode = 2 } elseif ($evalStage.exit_code -ne 0 -and $overallCode -eq 0) { $overallCode = 1 }
    } catch {
        $topLevelError = $_.Exception.Message
        if ($overallCode -eq 0) { $overallCode = 2 }
    } finally {
        $finishedAt = Get-IsoUtcNow
        $reports = [ordered]@{
            health = Get-ReportInfo $healthReport
            audit = Get-ReportInfo $auditReport
            index = Get-ReportInfo $indexReport
            retrieval = Get-ReportInfo $retrievalReport
        }
        $receipt = [ordered]@{
            schema_version = 1
            run_id = $runId
            vault = $vault
            started_at = $startedAt
            finished_at = $finishedAt
            exit_code = $overallCode
            status = if ($overallCode -eq 0) { 'passed_or_dirty_only' } elseif ($overallCode -eq 1) { 'checks_failed' } else { 'configuration_or_fixture_invalid' }
            stages = @($stages | ForEach-Object { $_ })
            reports = $reports
            error = $topLevelError
        }
        try {
            Write-JsonAtomic $MaintenanceFile ($receipt | ConvertTo-Json -Depth 8)
        } catch {
            $overallCode = 2
            [Console]::Error.WriteLine("last-maintenance write failed: $($_.Exception.Message)")
        }
        if (Test-Path -LiteralPath $tempDirectory -PathType Container) {
            Remove-Item -LiteralPath $tempDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
        Write-Output ($receipt | ConvertTo-Json -Depth 8)
    }
    exit $overallCode
} catch {
    [Console]::Error.WriteLine("memory maintenance configuration error: $($_.Exception.Message)")
    exit 2
}
