[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

$vault = (Resolve-Path -LiteralPath $VaultPath).Path
$enabledPath = Join-Path $vault '.obsidian\community-plugins.json'
if (-not (Test-Path -LiteralPath $enabledPath -PathType Leaf)) { throw "Plugin list not found: $enabledPath" }

$enabled = @(Get-Content -Raw -Encoding UTF8 $enabledPath | ConvertFrom-Json)
$registryUri = 'https://raw.githubusercontent.com/obsidianmd/obsidian-releases/master/community-plugins.json'
$headers = @{ 'User-Agent' = 'codex-memory-vault-installer' }
if ($env:GITHUB_TOKEN) { $headers.Authorization = "Bearer $($env:GITHUB_TOKEN)" }
$registry = Invoke-RestMethod -Uri $registryUri -Headers $headers
$pluginsRoot = Join-Path $vault '.obsidian\plugins'
$installed = @{}
if (Test-Path -LiteralPath $pluginsRoot -PathType Container) {
    foreach ($manifest in Get-ChildItem -LiteralPath $pluginsRoot -Filter 'manifest.json' -File -Recurse -Depth 1) {
        try {
            $metadata = Get-Content -Raw -Encoding UTF8 -LiteralPath $manifest.FullName | ConvertFrom-Json
            if ($metadata.id) { $installed[[string]$metadata.id] = $manifest.Directory.FullName }
        } catch {
            Write-Warning "Ignoring unreadable plugin manifest: $($manifest.FullName)"
        }
    }
}

foreach ($id in $enabled) {
    $entry = foreach ($plugin in $registry) {
        if ($plugin.id -eq $id) {
            $plugin
            break
        }
    }
    if (-not $entry) { throw "Plugin is missing from the Obsidian registry: $id" }

    $target = if ($installed.ContainsKey([string]$id)) { $installed[[string]$id] } else { Join-Path $pluginsRoot $id }
    $manifestPath = Join-Path $target 'manifest.json'
    if (-not $Force -and (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
        Write-Output "${id}: already installed."
        continue
    }
    if (-not $PSCmdlet.ShouldProcess($target, "Install latest release of $($entry.repo)")) { continue }

    $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$($entry.repo)/releases/latest" -Headers $headers
    [IO.Directory]::CreateDirectory($target) | Out-Null
    foreach ($name in @('manifest.json', 'main.js', 'styles.css')) {
        $asset = @($release.assets | Where-Object { $_.name -eq $name } | Select-Object -First 1)
        if ($asset.Count -eq 0) {
            if ($name -eq 'styles.css') { continue }
            throw "$id release $($release.tag_name) is missing $name"
        }
        Invoke-WebRequest -Uri $asset[0].browser_download_url -Headers $headers -OutFile (Join-Path $target $name)
    }
    Write-Output "${id}: installed $($release.tag_name)."
}
