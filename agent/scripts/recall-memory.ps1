param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string[]]$Keywords,

    [string]$VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
    [ValidateRange(1, 50)]
    [int]$TopK = 5,
    [switch]$IncludeHistory,
    [string]$AsOf = '',
    [ValidateSet(0, 1, 2)]
    [int]$ContextLevel = 0,
    [ValidateRange(1, 32768)]
    [int]$MaxTokens = 2048,
    [switch]$Audit,
    [switch]$Json,
    [string]$EnginePath = ''
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

if ([string]::IsNullOrWhiteSpace($EnginePath) -and -not [string]::IsNullOrWhiteSpace($env:MEMORY_HARBOR_ENGINE)) {
    $EnginePath = $env:MEMORY_HARBOR_ENGINE
}

$vault = [IO.Path]::GetFullPath($VaultPath)

$engineAvailable = -not [string]::IsNullOrWhiteSpace($EnginePath) -and (Test-Path -LiteralPath $EnginePath -PathType Leaf)
$engineUnderstandsLayout = $true
if ($engineAvailable) {
    $engineSource = [IO.File]::ReadAllText($EnginePath)
    $rootsMatch = [regex]::Match($engineSource, 'KNOWLEDGE_ROOTS\s*=\s*\(([^)]*)\)')
    if ($rootsMatch.Success -and $rootsMatch.Groups[1].Value -notmatch '"kb"') {
        $engineUnderstandsLayout = $false
        [Console]::Error.WriteLine('External hybrid engine predates the v2 kb/ layout; falling back to deterministic lexical recall.')
    }
}

if ($engineAvailable -and $engineUnderstandsLayout) {
    $arguments = @($EnginePath, 'recall') + @($Keywords) + @(
        '--vault', $vault,
        '--top-k', [string]$TopK,
        '--context-level', [string]$ContextLevel,
        '--max-tokens', [string]$MaxTokens
    )
    if ($IncludeHistory) { $arguments += '--include-history' }
    if (-not [string]::IsNullOrWhiteSpace($AsOf)) { $arguments += @('--as-of', $AsOf) }
    if ($Audit) { $arguments += '--audit' }
    if ($Json) { $arguments += '--json' }

    $launcher = Get-Command py -ErrorAction SilentlyContinue
    if ($null -ne $launcher) {
        & $launcher.Source -3 @arguments
    } else {
        & python @arguments
    }
    exit $LASTEXITCODE
}

if (-not [string]::IsNullOrWhiteSpace($AsOf) -or $ContextLevel -ne 0 -or $Audit) {
    [Console]::Error.WriteLine('Hybrid engine is unavailable; temporal, progressive-context, or audit options cannot fall back safely.')
    exit 2
}

$fallback = Join-Path $PSScriptRoot 'find-memory.ps1'
$hostName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
$hostPath = Join-Path $PSHOME $hostName
$fallbackArguments = @('-NoProfile')
if ($hostName -ieq 'powershell.exe') { $fallbackArguments += @('-ExecutionPolicy', 'Bypass') }
$fallbackArguments += @('-File', $fallback, '-VaultPath', $vault, '-Keywords') + @($Keywords) + @('-TopK', [string]$TopK)
if ($IncludeHistory) { $fallbackArguments += '-IncludeHistory' }
if ($Json) { $fallbackArguments += '-Json' }
& $hostPath @fallbackArguments
exit $LASTEXITCODE
