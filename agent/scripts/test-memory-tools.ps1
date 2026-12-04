param(
    [string]$FindScript = (Join-Path $PSScriptRoot 'find-memory.ps1'),
    [string]$EvaluationScript = (Join-Path $PSScriptRoot 'test-memory-retrieval.ps1'),
    [string]$CaptureScript = (Join-Path $PSScriptRoot 'capture-memory.ps1'),
    [string]$RecallScript = (Join-Path $PSScriptRoot 'recall-memory.ps1'),
    [string]$HealthScript = (Join-Path $PSScriptRoot 'check-memory-health.ps1'),
    [string]$SecretScript = (Join-Path $PSScriptRoot '..\..\scripts\test-repository-secrets.ps1')
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Assert-True([bool]$Condition, [string]$Name) {
    if (-not $Condition) { throw "FAIL: $Name" }
    Write-Output "PASS: $Name"
}

function Read-Utf8([string]$Path) {
    return ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Path))).TrimStart([char]0xFEFF)
}

function Write-Fixture([string]$RelativePath, [string]$Content) {
    $path = Join-Path $temporaryVault $RelativePath
    $directory = Split-Path -Parent $path
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) { [void](New-Item -ItemType Directory -Path $directory -Force) }
    [IO.File]::WriteAllText($path, $Content, [Text.UTF8Encoding]::new($false))
}

function Invoke-Child([string]$ScriptPath, [string[]]$Arguments, [string]$ErrorFile) {
    $hostName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $hostPath = Join-Path $PSHOME $hostName
    $hostArguments = @('-NoProfile')
    if ($PSVersionTable.PSEdition -ne 'Core') { $hostArguments += @('-ExecutionPolicy', 'Bypass') }
    $hostArguments += @('-File', $ScriptPath)
    $hostArguments += $Arguments
    $previousPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $stdout = & $hostPath @hostArguments 2> $ErrorFile
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    return [pscustomobject]@{ ExitCode = $exitCode; Stdout = ($stdout -join [Environment]::NewLine) }
}

function Invoke-FindCase([string]$Vault, [string]$KeywordArgument, [int]$TopK, [bool]$History, [string]$ErrorFile) {
    $arguments = @('-VaultPath', $Vault, '-Keywords', $KeywordArgument, '-TopK', [string]$TopK, '-Json')
    if ($History) { $arguments += '-IncludeHistory' }
    $run = Invoke-Child $FindScript $arguments $ErrorFile
    if ($run.ExitCode -ne 0) { throw "find child failed with exit $($run.ExitCode)" }
    return ($run.Stdout | ConvertFrom-Json)
}

if (-not (Test-Path -LiteralPath $FindScript -PathType Leaf)) { throw 'find-memory.ps1 is missing.' }
if (-not (Test-Path -LiteralPath $EvaluationScript -PathType Leaf)) { throw 'test-memory-retrieval.ps1 is missing.' }
if (-not (Test-Path -LiteralPath $CaptureScript -PathType Leaf)) { throw 'capture-memory.ps1 is missing.' }
if (-not (Test-Path -LiteralPath $RecallScript -PathType Leaf)) { throw 'recall-memory.ps1 is missing.' }
if (-not (Test-Path -LiteralPath $HealthScript -PathType Leaf)) { throw 'check-memory-health.ps1 is missing.' }
if (-not (Test-Path -LiteralPath $SecretScript -PathType Leaf)) { throw 'test-repository-secrets.ps1 is missing.' }
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ('memory-tools-' + [guid]::NewGuid().ToString('N'))
$temporaryVault = Join-Path $temporaryRoot 'vault'
$errorFile = Join-Path $temporaryRoot 'child.err'
$tests = 0
try {
    [void](New-Item -ItemType Directory -Path $temporaryRoot)
    [void](New-Item -ItemType Directory -Path $temporaryVault)

    $secretRepo = Join-Path $temporaryRoot 'secret-repo'
    [void](New-Item -ItemType Directory -Path $secretRepo)
    & git -C $secretRepo init --quiet
    if ($LASTEXITCODE -ne 0) { throw 'Unable to initialize secret-scanner fixture repository.' }
    & git -C $secretRepo config core.autocrlf false
    if ($LASTEXITCODE -ne 0) { throw 'Unable to configure secret-scanner fixture repository.' }
    $cjkFileName = (-join @([char]0x672A, [char]0x547D, [char]0x540D)) + '.md'
    [IO.File]::WriteAllText((Join-Path $secretRepo $cjkFileName), "# Fixture`n", [Text.UTF8Encoding]::new($false))
    & git -C $secretRepo add -- $cjkFileName
    if ($LASTEXITCODE -ne 0) { throw 'Unable to stage secret-scanner CJK fixture.' }
    $secretScan = Invoke-Child $SecretScript @('-RepoRoot', $secretRepo) $errorFile
    Assert-True ($secretScan.ExitCode -eq 0 -and $secretScan.Stdout -match 'SECRET CHECK PASS') 'secret scanner accepts CJK repository paths'; $tests++

    $cjkKeyword = -join @([char]0x4E2D, [char]0x534E)
    $currentHeading = -join @([char]0x5F53, [char]0x524D, [char]0x72B6, [char]0x6001, [char]0x4E0E, [char]0x6838, [char]0x9A8C)
    $verificationDate = -join @([char]0x6838, [char]0x9A8C, [char]0x65E5, [char]0x671F, [char]0xFF1A)
    $currentFact = -join @([char]0x5F53, [char]0x524D, [char]0x4E8B, [char]0x5B9E, [char]0xFF1A)
    $liveVerification = -join @([char]0x5B9E, [char]0x65F6, [char]0x6838, [char]0x9A8C, [char]0x5165, [char]0x53E3, [char]0xFF1A)
    Write-Fixture 'AGENTS.md' "# Fixture Root Rules`n`nRoot-only marker for startup retrieval."
    Write-Fixture 'kb\current.md' ("---`ntype: note`nscope: alpha-memory`nstatus: active`nupdated: 2026-07-10`ntags:`n  - alpha`nsensitivity: internal`n---`n`n# Alpha Current Guide`n`n## Current Status`n`nFresh literal and alpha are the current facts. Unicode literal: $cjkKeyword.`n`n## History`n`nLegacy needle belonged to the old implementation.")
    Write-Fixture 'kb\newer.md' "---`ntype: note`nscope: other`nstatus: active`nupdated: 2026-07-11`ntags:`n  - secondary`nsensitivity: internal`n---`n`n# Newer Secondary Page`n`nAlpha appears only once in this body."
    Write-Fixture 'kb\sensitive.md' "---`ntype: note`nscope: secure-memory`nstatus: active`nupdated: 2026-07-09`ntags:`n  - security`n  - FixtureTagSecret`nsensitivity: sensitive`nreview_after: 2026-10-01`nunknown_private_field: must-not-escape`n---`n`n# Secure Fixture SecretTitleLiteral`n`n## Secret Section Literal`n`nSensitive marker with password=FixturePassword123 and token=FixtureToken456 and access_key=AKIAIOSFODNN7EXAMPLE."
    Write-Fixture 'kb\missing-sensitivity.md' "---`ntype: note`nscope: secure-memory`nstatus: active`nupdated: 2026-07-09`ntags:`n  - MissingSensitivityTag`n---`n`n# Missing Sensitivity SecretTitle`n`n## Secret Missing Section`n`nMissing sensitivity marker with token=MissingSensitivityToken and access_key=AKIAIOSFODNN7EXAMPLE."
    Write-Fixture 'kb\invalid-sensitivity.md' "---`ntype: note`nscope: secure-memory`nstatus: active`nupdated: 2026-07-09`ntags:`n  - InvalidSensitivityTag`nsensitivity: classified-private`n---`n`n# Invalid Sensitivity SecretTitle`n`n## Secret Invalid Section`n`nInvalid sensitivity marker with token=InvalidSensitivityToken and access_key=AKIAIOSFODNN7EXAMPLE."
    Write-Fixture 'kb\redaction.md' "---`ntype: note`nscope: redaction`nstatus: active`nupdated: 2026-07-08`ntags:`n  - output-safety`nsensitivity: internal`n---`n`n# Redaction Fixture`n`nRedactable marker uses token=Abcd1234Abcd1234Abcd1234Abcd1234 and Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJmaXh0dXJlIn0.signaturevalue."
    Write-Fixture 'kb\paused.md' "---`ntype: note`nscope: archive`nstatus: paused`nupdated: 2026-01-01`ntags:`n  - paused`nsensitivity: internal`n---`n`n# Paused Fixture`n`nPaused-only marker."
    Write-Fixture 'kb\draft.md' "---`ntype: note`nscope: drafts`nstatus: draft`nupdated: 2026-07-10`ntags:`n  - draft`nsensitivity: internal`n---`n`n# Draft Fixture`n`nDraft-only marker."
    Write-Fixture 'kb\malformed.md' "---`ntype: note`nscope: malformed`nstatus active`nupdated: 2026-07-10`n---`n`n# Malformed Fixture`n`nMalformed-only marker."
    Write-Fixture 'kb\unbalanced-list.md' "---`ntype: note`nscope: malformed`nstatus: active`nupdated: 2026-07-10`ntags: [`nsensitivity: internal`n---`n`n# Unbalanced List Fixture`n`nUnbalanced-list-only marker."
    $unclosedQuoteFixture = "---`ntype: note`nscope: malformed`nstatus: active`nupdated: 2026-07-10`ntitle: " + ([char]0x22) + "unclosed`nsensitivity: internal`n---`n`n# Unclosed Quote Fixture`n`nUnclosed-quote-only marker."
    Write-Fixture 'kb\unclosed-quote.md' $unclosedQuoteFixture
    Write-Fixture 'kb\orphan-list-item.md' "---`ntype: note`nscope: malformed`nstatus: active`nupdated: 2026-07-10`ntitle: ordinary`n  - orphan`nsensitivity: internal`n---`n`n# Orphan List Fixture`n`nOrphan-list-only marker."
    Write-Fixture 'kb\indented-key.md' "---`ntype: note`nscope: malformed`n  status: active`nupdated: 2026-07-10`nsensitivity: internal`n---`n`n# Indented Key Fixture`n`nIndented-key-only marker."
    Write-Fixture 'kb\invalid-date.md' "---`ntype: note`nscope: dates`nstatus: active`nupdated: 07/10/2026`ntags:`n  - dates`nsensitivity: internal`n---`n`n# Invalid Date Fixture`n`nDate-order marker alpha."
    Write-Fixture 'kb\authority-order.md' ("---`ntype: note`nscope: authority-order`nstatus: active`nupdated: 2026-07-12`ntags:`n  - authority`nsensitivity: sensitive`nreview_after: 2026-10-01`n---`n`n# Authority Fixture`n`n## Intro Before Current`n`nThis heading incorrectly precedes current status.`n`n## $currentHeading`n`n- $verificationDate 2026-07-10`n- $currentFact current baseline`n- $liveVerification run live check`n`n## 2026-07-11 Incident`n`n### 2026-07-12 Follow-up")
    Write-Fixture 'archive\ops\history.md' "---`ntype: receipt`nscope: agent-ops`nstatus: done`nupdated: 2026-06-01`ntags:`n  - history`nsensitivity: internal`n---`n`n# Historical Receipt`n`nOps-only marker."
    Write-Fixture 'archive\frozen-noise.md' "---`ntype: note`nscope: inbox`nstatus: active`nupdated: 2026-07-10`n---`n`n# Inbox Noise`n`nExcluded marker."
    Write-Fixture 'raw\noise.md' "# Raw Noise`n`nExcluded marker."
    Write-Fixture 'templates\noise.md' "# Template Noise`n`nExcluded marker."
    Write-Fixture 'kb\current.md.bak-fixture' "---`ntype: note`nscope: backup`nstatus: active`nupdated: 2026-07-10`n---`n`n# Backup Noise`n`nExcluded marker and alpha."
    [IO.File]::WriteAllText((Join-Path $temporaryVault 'dirty.tmp'), 'untracked-like state', [Text.UTF8Encoding]::new($false))

    $default = Invoke-FindCase $temporaryVault ("alpha," + $cjkKeyword) 10 $false $errorFile
    Assert-True ($default.results[0].path -eq 'kb/current.md') 'literal CJK and field ranking prefer the current guide'; $tests++
    Assert-True (@($default.results.path) -notcontains 'kb/current.md.bak-fixture') 'backup copies are excluded'; $tests++
    Assert-True (@($default.results.path) -notcontains 'archive/ops/history.md') 'ops receipts are excluded by default'; $tests++
    Assert-True (@($default.diagnostics | Where-Object { $_.path -eq 'kb/invalid-date.md' -and $_.issue -eq 'invalid_updated' }).Count -eq 1) 'invalid dates are diagnosed and treated as oldest'; $tests++

    $historyDefault = Invoke-FindCase $temporaryVault 'legacy needle' 10 $false $errorFile
    Assert-True ($historyDefault.result_count -eq 0) 'history-only section matches are excluded by default'; $tests++
    $historyEnabled = Invoke-FindCase $temporaryVault 'legacy needle' 10 $true $errorFile
    Assert-True ($historyEnabled.results[0].path -eq 'kb/current.md' -and [bool]$historyEnabled.results[0].historical) 'history-only matches require IncludeHistory'; $tests++
    $pausedDefault = Invoke-FindCase $temporaryVault 'paused-only marker' 10 $false $errorFile
    Assert-True ($pausedDefault.result_count -eq 0) 'paused pages are excluded by default'; $tests++
    $pausedHistory = Invoke-FindCase $temporaryVault 'paused-only marker,ops-only marker' 10 $true $errorFile
    Assert-True (@($pausedHistory.results.path) -contains 'kb/paused.md' -and @($pausedHistory.results.path) -contains 'archive/ops/history.md') 'IncludeHistory admits paused pages and ops receipts'; $tests++

    $excluded = Invoke-FindCase $temporaryVault 'excluded marker' 10 $false $errorFile
    Assert-True ($excluded.result_count -eq 0) 'raw templates archive drafts and backups stay outside the default corpus'; $tests++
    $draft = Invoke-FindCase $temporaryVault 'draft-only marker' 10 $true $errorFile
    Assert-True ($draft.result_count -eq 0) 'draft pages remain excluded when history is enabled'; $tests++
    $malformed = Invoke-FindCase $temporaryVault 'malformed-only marker' 10 $false $errorFile
    Assert-True ($malformed.result_count -eq 0 -and @($malformed.diagnostics | Where-Object { $_.path -eq 'kb/malformed.md' }).Count -eq 1) 'malformed frontmatter fails closed with a path diagnostic'; $tests++
    foreach ($malformedCase in @(
        @{ Keyword = 'unbalanced-list-only marker'; Path = 'kb/unbalanced-list.md' },
        @{ Keyword = 'unclosed-quote-only marker'; Path = 'kb/unclosed-quote.md' },
        @{ Keyword = 'orphan-list-only marker'; Path = 'kb/orphan-list-item.md' },
        @{ Keyword = 'indented-key-only marker'; Path = 'kb/indented-key.md' }
    )) {
        $malformedOutput = Invoke-FindCase $temporaryVault $malformedCase.Keyword 10 $false $errorFile
        Assert-True ($malformedOutput.result_count -eq 0 -and @($malformedOutput.diagnostics | Where-Object { $_.path -eq $malformedCase.Path -and $_.issue -eq 'invalid_or_missing_frontmatter' }).Count -eq 1) ("malformed frontmatter fails closed: " + $malformedCase.Path); $tests++
    }

    $sensitive = Invoke-FindCase $temporaryVault 'sensitive marker' 5 $false $errorFile
    $sensitiveJson = $sensitive | ConvertTo-Json -Depth 8 -Compress
    Assert-True ($sensitive.results[0].snippet -eq '[sensitive content omitted]') 'sensitive snippets are omitted'; $tests++
    Assert-True ($sensitiveJson -notmatch 'FixturePassword|FixtureToken|FixtureTagSecret|SecretTitleLiteral|Secret Section Literal|AKIAIOSFODNN7EXAMPLE|unknown_private_field|must-not-escape') 'sensitive values and untrusted result fields do not escape'; $tests++
    $missingSensitivity = Invoke-FindCase $temporaryVault 'sensitivity marker' 10 $false $errorFile
    $missingSensitivityJson = $missingSensitivity | ConvertTo-Json -Depth 8 -Compress
    Assert-True (@($missingSensitivity.results | Where-Object { $_.path -eq 'kb/missing-sensitivity.md' -and $_.snippet -eq '[sensitive content omitted]' }).Count -eq 1) 'missing sensitivity fails closed'; $tests++
    Assert-True ($missingSensitivityJson -notmatch 'MissingSensitivityToken|MissingSensitivityTag|SecretTitle|Secret Missing Section|AKIAIOSFODNN7EXAMPLE') 'missing sensitivity suppresses all untrusted fields'; $tests++
    $invalidSensitivity = Invoke-FindCase $temporaryVault 'invalid sensitivity marker' 10 $false $errorFile
    $invalidSensitivityJson = $invalidSensitivity | ConvertTo-Json -Depth 8 -Compress
    Assert-True (@($invalidSensitivity.results | Where-Object { $_.path -eq 'kb/invalid-sensitivity.md' -and $_.snippet -eq '[sensitive content omitted]' }).Count -eq 1) 'invalid sensitivity fails closed'; $tests++
    Assert-True ($invalidSensitivityJson -notmatch 'InvalidSensitivityToken|InvalidSensitivityTag|SecretTitle|Secret Invalid Section|AKIAIOSFODNN7EXAMPLE') 'invalid sensitivity suppresses all untrusted fields'; $tests++
    $redacted = Invoke-FindCase $temporaryVault 'redactable marker' 5 $false $errorFile
    $redactedJson = $redacted | ConvertTo-Json -Depth 8 -Compress
    Assert-True ($redactedJson -notmatch 'Abcd1234Abcd1234|eyJhbGci|AKIAIOSFODNN7EXAMPLE') 'secret-like values are redacted from non-sensitive snippets'; $tests++

    $root = Invoke-FindCase $temporaryVault 'root-only marker' 5 $false $errorFile
    Assert-True ($root.results[0].path -eq 'AGENTS.md') 'approved root startup files remain searchable without frontmatter'; $tests++
    $first = Invoke-FindCase $temporaryVault 'alpha' 10 $false $errorFile
    $second = Invoke-FindCase $temporaryVault 'alpha' 10 $false $errorFile
    Assert-True ((@($first.results.path) -join '|') -ceq (@($second.results.path) -join '|')) 'repeated retrieval is path-order deterministic in a dirty-like vault'; $tests++

    $hybridRun = Invoke-Child $RecallScript @('-VaultPath', $temporaryVault, '-Keywords', 'alpha', '-TopK', '5', '-Json') $errorFile
    $hybridResult = $hybridRun.Stdout | ConvertFrom-Json
    # v2: 引擎理解 kb/ 布局时走 RRF 混合召回；引擎早于 v2 时必须安全降级到词法召回。
    # 两条路径都算通过，但都必须退出码 0 且返回非空结果——静默返回空壳不算通过。
    $hybridIsRrf = $hybridResult.retrieval -eq 'field+bm25+wikilink+temporal-rrf'
    $hybridIsLexicalFallback = @($hybridResult.PSObject.Properties.Name) -notcontains 'retrieval'
    Assert-True ($hybridRun.ExitCode -eq 0 -and ($hybridIsRrf -or $hybridIsLexicalFallback) -and @($hybridResult.results).Count -gt 0) 'hybrid recall wrapper invokes the RRF engine or safely falls back'; $tests++

    $fixtureHealthPath = Join-Path $temporaryRoot 'authority-health.json'
    $fixtureIndexPath = Join-Path $temporaryRoot 'authority-index.json'
    $fixtureAuditPath = Join-Path $temporaryRoot 'authority-audit.json'
    $healthRun = Invoke-Child $HealthScript @('-VaultPath', $temporaryVault, '-OutputFile', $fixtureHealthPath, '-IndexFile', $fixtureIndexPath, '-AuditFile', $fixtureAuditPath) $errorFile
    $healthResult = Read-Utf8 $fixtureHealthPath | ConvertFrom-Json
    $authorityFindings = @($healthResult.current_authority_findings | Where-Object { $_ -match 'kb\\authority-order\.md' })
    Assert-True ($healthRun.ExitCode -eq 0 -and $authorityFindings.Count -eq 3) 'health gate detects current heading order, top-level dated history, and newer history date'; $tests++

    $captureRun = Invoke-Child $CaptureScript @('-VaultPath', $temporaryVault, '-Kind', 'decision', '-Title', 'Fixture decision', '-Content', 'Use the verified fixture workflow.', '-Source', 'self-test', '-Subject', 'fixture-workflow', '-ObservedAt', '2026-07-15T10:00:00Z', '-Supersedes', 'mem-old-fixture', '-Confidence', '0.90', '-Json') $errorFile
    $captureResult = $captureRun.Stdout | ConvertFrom-Json
    Assert-True ($captureRun.ExitCode -eq 0 -and (Test-Path -LiteralPath $captureResult.path)) 'capture creates an atomic inbox candidate'; $tests++
    $captureContent = Read-Utf8 $captureResult.path
    Assert-True ($captureContent -match 'status: draft' -and $captureContent -match 'AGENTS\.md') 'capture candidate records draft state and suggested destination'; $tests++
    Assert-True ($captureContent -match 'memory_id: mem-' -and $captureContent -match 'subject: "fixture-workflow"' -and $captureContent -match 'observed_at: 2026-07-15T10:00:00Z' -and $captureContent -match 'supersedes: "mem-old-fixture"' -and $captureContent -match 'confidence: 0.90') 'capture candidate records temporal provenance and supersession'; $tests++
    $captureSecret = Invoke-Child $CaptureScript @('-VaultPath', $temporaryVault, '-Kind', 'fact', '-Title', 'Unsafe', '-Content', 'token=ghp_abcdefghijklmnopqrstuvwxyz123456', '-Json') $errorFile
    Assert-True ($captureSecret.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($captureSecret.Stdout)) 'capture rejects common secret patterns without output'; $tests++

    $badTopK = Invoke-Child $FindScript @('-VaultPath', $temporaryVault, '-Keywords', 'alpha', '-TopK', '0', '-Json') $errorFile
    Assert-True ($badTopK.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($badTopK.Stdout)) 'malformed TopK exits 2 without misleading success output'; $tests++
    $nonNumericTopK = Invoke-Child $FindScript @('-VaultPath', $temporaryVault, '-Keywords', 'alpha', '-TopK', 'not-a-number', '-Json') $errorFile
    Assert-True ($nonNumericTopK.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($nonNumericTopK.Stdout)) 'non-numeric TopK exits 2 without binder leakage'; $tests++
    $secretInput = Invoke-Child $FindScript @('-VaultPath', $temporaryVault, '-Keywords', 'token=DoNotSearchThisValue', '-Json') $errorFile
    Assert-True ($secretInput.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($secretInput.Stdout)) 'secret-like keyword input exits 2 without echoing the value'; $tests++
    $awsInput = Invoke-Child $FindScript @('-VaultPath', $temporaryVault, '-Keywords', 'AKIAIOSFODNN7EXAMPLE', '-Json') $errorFile
    Assert-True ($awsInput.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($awsInput.Stdout)) 'AWS access-key keyword input exits 2 without echoing the value'; $tests++
    $npmInput = Invoke-Child $FindScript @('-VaultPath', $temporaryVault, '-Keywords', 'npm_123456789012345678901234', '-Json') $errorFile
    Assert-True ($npmInput.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($npmInput.Stdout)) 'npm token keyword input exits 2 without echoing the value'; $tests++
    $stripeInput = Invoke-Child $FindScript @('-VaultPath', $temporaryVault, '-Keywords', 'sk_live_12345678901234567890', '-Json') $errorFile
    Assert-True ($stripeInput.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($stripeInput.Stdout)) 'Stripe key keyword input exits 2 without echoing the value'; $tests++

    $strictTopK = Read-Utf8 (Join-Path $PSScriptRoot '..\evals\retrieval-cases.json') | ConvertFrom-Json
    $strictTopK.cases[0].top_k = $true
    $strictTopKPath = Join-Path $temporaryRoot 'strict-top-k.json'
    [IO.File]::WriteAllText($strictTopKPath, ($strictTopK | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $strictTopKRun = Invoke-Child $EvaluationScript @('-VaultPath', $temporaryVault, '-CasesFile', $strictTopKPath, '-NoWrite') $errorFile
    Assert-True ($strictTopKRun.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($strictTopKRun.Stdout)) 'boolean top_k is rejected without coercion'; $tests++
    $strictBool = Read-Utf8 (Join-Path $PSScriptRoot '..\evals\retrieval-cases.json') | ConvertFrom-Json
    $strictBool.cases[0].include_history = 'false'
    $strictBoolPath = Join-Path $temporaryRoot 'strict-bool.json'
    [IO.File]::WriteAllText($strictBoolPath, ($strictBool | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $strictBoolRun = Invoke-Child $EvaluationScript @('-VaultPath', $temporaryVault, '-CasesFile', $strictBoolPath, '-NoWrite') $errorFile
    Assert-True ($strictBoolRun.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($strictBoolRun.Stdout)) 'string include_history is rejected without coercion'; $tests++
    $strictKeyword = Read-Utf8 (Join-Path $PSScriptRoot '..\evals\retrieval-cases.json') | ConvertFrom-Json
    $strictKeyword.cases[0].keywords = @($true)
    $strictKeywordPath = Join-Path $temporaryRoot 'strict-keyword.json'
    [IO.File]::WriteAllText($strictKeywordPath, ($strictKeyword | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $strictKeywordRun = Invoke-Child $EvaluationScript @('-VaultPath', $temporaryVault, '-CasesFile', $strictKeywordPath, '-NoWrite') $errorFile
    Assert-True ($strictKeywordRun.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($strictKeywordRun.Stdout)) 'boolean keyword is rejected without coercion'; $tests++

    $realCasesPath = Join-Path $PSScriptRoot '..\evals\retrieval-cases.json'
    $invalidCases = Read-Utf8 $realCasesPath | ConvertFrom-Json
    $invalidCases.cases[0].expected_paths[0] = '../escape.md'
    $invalidCasesPath = Join-Path $temporaryRoot 'invalid-cases.json'
    [IO.File]::WriteAllText($invalidCasesPath, ($invalidCases | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    $pathEscape = Invoke-Child $EvaluationScript @('-VaultPath', $temporaryVault, '-CasesFile', $invalidCasesPath, '-NoWrite') $errorFile
    Assert-True ($pathEscape.ExitCode -eq 2 -and [string]::IsNullOrWhiteSpace($pathEscape.Stdout)) 'evaluation fixtures reject path escape before execution'; $tests++

    Write-Output ("SELF-TEST PASS: {0} assertions on PowerShell {1}" -f $tests, $PSVersionTable.PSVersion)
    exit 0
} catch {
    [Console]::Error.WriteLine("SELF-TEST FAIL: $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)")
    exit 1
} finally {
    if (Test-Path -LiteralPath $temporaryRoot) { Remove-Item -LiteralPath $temporaryRoot -Recurse -Force }
}
