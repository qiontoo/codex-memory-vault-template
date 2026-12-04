param(
    [string]$VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [string]$CasesFile,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

if (-not $CasesFile) {
    $CasesFile = Join-Path $VaultPath 'agent\evals\real-query-cases.json'
}

$recallScript = Join-Path $PSScriptRoot 'recall-memory.ps1'
$cases = (Get-Content -Raw -Encoding UTF8 $CasesFile | ConvertFrom-Json).cases
$rows = @()
$hits = 0

foreach ($case in $cases) {
    $keywords = @($case.keywords)
    if ($keywords.Count -eq 0) {
        $keywords = @($case.query -split '\s+' | Where-Object { $_ } | Select-Object -First 8)
    }
    $out = & $recallScript -VaultPath $VaultPath -Keywords $keywords -TopK 5 -Json 2>$null | ConvertFrom-Json
    $paths = @($out.results | ForEach-Object { $_.path })
    $ok = @($case.expected | Where-Object { $paths -contains $_ }).Count -eq @($case.expected).Count
    if ($ok) { $hits++ }
    $rows += [ordered]@{
        id = $case.id
        expected = @($case.expected)
        results = $paths
        passed = $ok
    }
}

$report = [ordered]@{
    schema_version = 1
    cases = $rows
    passed = ($hits -eq $cases.Count)
    top3_recall = [math]::Round((($rows | Where-Object { $_.passed }).Count / [double]$cases.Count), 3)
    case_count = $cases.Count
}

if ($Json) {
    $report | ConvertTo-Json -Depth 6
} else {
    "REAL QUERY BENCH: $hits/$($cases.Count) cases passed; top3_recall=$($report.top3_recall)"
}
