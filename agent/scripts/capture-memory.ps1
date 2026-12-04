param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('fact', 'decision', 'progress', 'mistake', 'open-loop', 'procedure', 'project', 'preference')]
    [string]$Kind,

    [Parameter(Mandatory = $true)]
    [string]$Title,

    [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
    [string]$Content,

    [string]$Source = 'agent-session',

    [ValidateSet('public', 'internal', 'sensitive')]
    [string]$Sensitivity = 'internal',

    [string]$Subject = '',
    [string]$ObservedAt = '',
    [string]$ValidFrom = '',
    [string]$ValidTo = '',
    [string[]]$Supersedes = @(),
    [ValidateRange(0.0, 1.0)]
    [double]$Confidence = 1.0,

    [string]$VaultPath = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,

    [switch]$DryRun,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Stop-InputError([string]$Message) {
    [Console]::Error.WriteLine($Message)
    exit 2
}

function Quote-Yaml([string]$Value) {
    return '"' + $Value.Replace('\', '\\').Replace('"', '\"').Replace("`r", ' ').Replace("`n", ' ') + '"'
}

function Convert-ToMoment([string]$Value, [string]$Name, [DateTimeOffset]$DefaultValue) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return $DefaultValue }
    try {
        return [DateTimeOffset]::Parse(
            $Value,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::AssumeUniversal
        ).ToUniversalTime()
    } catch {
        Stop-InputError ($Name + ' must be an ISO date or timestamp.')
    }
}

function Format-Moment([DateTimeOffset]$Value) {
    return $Value.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Get-Sha256Prefix([string]$Value) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Value)
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant().Substring(0, 16)
    } finally {
        $sha.Dispose()
    }
}

if ([string]::IsNullOrWhiteSpace($Title) -or [string]::IsNullOrWhiteSpace($Content)) {
    Stop-InputError 'Title and Content must not be empty.'
}

$secretPatterns = @(
    '-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----',
    '\bgh[pousr]_[A-Za-z0-9]{20,}\b',
    '\bsk-(?:proj-|admin-)?[A-Za-z0-9_-]{20,}\b',
    '\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b',
    '(?i)\b(password|passwd|access[_-]?token|refresh[_-]?token|client[_-]?secret|api[_-]?key|authorization)\b\s*[:=]\s*[''"]?[A-Za-z0-9._~+/-]{12,}'
)
$combined = "$Title`n$Content`n$Source"
foreach ($pattern in $secretPatterns) {
    if ($combined -match $pattern) {
        Stop-InputError 'Capture rejected by secret-pattern scanner.'
    }
}

$destinations = @{
    'fact'       = 'now.md (one line + link) plus the owning kb/ page'
    'decision'   = 'AGENTS.md for the executable rule, kb/ page for the rationale'
    'progress'   = 'the owning kb/ page current-state section'
    'mistake'    = 'the owning kb/ page pitfalls section, or agent/practices.md if cross-domain'
    'open-loop'  = 'TODO.md'
    'procedure'  = 'kb/'
    'project'    = 'kb/'
    'preference' = 'user.md'
}

$vault = [IO.Path]::GetFullPath($VaultPath)
$inbox = Join-Path $vault 'agent\inbox'
$now = [DateTimeOffset]::Now
$slug = $Title.Normalize([Text.NormalizationForm]::FormKC).ToLowerInvariant()
$slug = [regex]::Replace($slug, '[^\p{L}\p{Nd}]+', '-').Trim('-')
if ([string]::IsNullOrWhiteSpace($slug)) { $slug = 'memory-candidate' }
if ($slug.Length -gt 60) { $slug = $slug.Substring(0, 60).Trim('-') }
$recorded = $now.ToUniversalTime()
$observed = Convert-ToMoment $ObservedAt 'ObservedAt' $recorded
$validStart = Convert-ToMoment $ValidFrom 'ValidFrom' $observed
$validEnd = if ([string]::IsNullOrWhiteSpace($ValidTo)) { $null } else { Convert-ToMoment $ValidTo 'ValidTo' $recorded }
if ($null -ne $validEnd -and $validEnd -le $validStart) {
    Stop-InputError 'ValidTo must be later than ValidFrom.'
}
$cleanSupersedes = @($Supersedes | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object { $_.Trim() })
foreach ($memoryId in $cleanSupersedes) {
    if ($memoryId -notmatch '^mem-[a-z0-9-]{8,80}$') { Stop-InputError 'Supersedes contains an invalid memory ID.' }
}
$subjectValue = if ([string]::IsNullOrWhiteSpace($Subject)) { $slug } else { $Subject.Trim() }
$recordedText = Format-Moment $recorded
$memoryId = 'mem-' + (Get-Sha256Prefix ($recordedText + "`n" + $Title + "`n" + $Content))
$target = Join-Path $inbox ($now.ToString('yyyy-MM-dd') + '-' + $slug + '.md')
$suffix = 2
while (Test-Path -LiteralPath $target) {
    $target = Join-Path $inbox ($now.ToString('yyyy-MM-dd') + '-' + $slug + '-' + $suffix + '.md')
    $suffix++
}

$metadata = @(
    '---'
    'type: receipt'
    'scope: agent-inbox'
    'status: draft'
    ('updated: ' + $now.ToString('yyyy-MM-dd'))
    ('sensitivity: ' + $Sensitivity)
    ('memory_id: ' + $memoryId)
    ('memory_kind: ' + $Kind)
    ('source: ' + (Quote-Yaml $Source))
    ('subject: ' + (Quote-Yaml $subjectValue))
    ('confidence: ' + $Confidence.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture))
    ('recorded_at: ' + $recordedText)
    ('observed_at: ' + (Format-Moment $observed))
    ('valid_from: ' + (Format-Moment $validStart))
)
if ($null -ne $validEnd) { $metadata += ('valid_to: ' + (Format-Moment $validEnd)) }
if ($cleanSupersedes.Count -gt 0) { $metadata += ('supersedes: ' + (Quote-Yaml ($cleanSupersedes -join ','))) }

$rendered = (@($metadata + @(
    '---'
    ''
    ('# ' + $Title.Trim())
    ''
    '## Candidate Memory'
    ''
    $Content.Trim()
    ''
    '## Review'
    ''
    ('- Suggested destination: `' + $destinations[$Kind] + '`')
    '- [ ] Confirm the content is durable and not a session transcript.'
    '- [ ] Deduplicate and prefer merging an existing page.'
    '- [ ] Remove secrets and raw high-risk material.'
    ''
)) -join "`n")

if (-not $DryRun) {
    [IO.Directory]::CreateDirectory($inbox) | Out-Null
    $temporary = Join-Path $inbox ('.capture-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temporary, $rendered, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $target
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    }
}

$result = [ordered]@{
    schema_version = 1
    action = if ($DryRun) { 'preview' } else { 'created' }
    path = $target
    kind = $Kind
    sensitivity = $Sensitivity
    memory_id = $memoryId
    subject = $subjectValue
    recorded_at = $recordedText
    observed_at = Format-Moment $observed
    valid_from = Format-Moment $validStart
    valid_to = if ($null -eq $validEnd) { $null } else { Format-Moment $validEnd }
    supersedes = $cleanSupersedes
    confidence = $Confidence
    suggested_destination = $destinations[$Kind]
}
if ($Json) {
    $result | ConvertTo-Json
} else {
    "CAPTURE $($result.action.ToUpperInvariant()): $target"
    if ($DryRun) { $rendered }
}
