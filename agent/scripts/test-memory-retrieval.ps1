param(
    [string]$VaultPath,
    [string]$CasesFile,
    [string]$OutputFile,
    [switch]$NoWrite
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Stop-FixtureError([string]$Message) {
    [Console]::Error.WriteLine("retrieval fixture error: $Message")
    exit 2
}

function Read-Utf8([string]$Path) {
    return ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Path))).TrimStart([char]0xFEFF)
}

function Write-Utf8Atomic([string]$Path, [string]$Content) {
    $directory = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $directory -PathType Container)) { throw "Output directory does not exist: $directory" }
    $temporary = Join-Path $directory ('.memory-eval-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temporary, $Content, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath $temporary -Destination $Path -Force
    } finally {
        if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
    }
}

function Get-RelativePath([string]$Path) {
    return $Path.Replace('\', '/').TrimStart([char[]]@('.', '/'))
}

function Test-SafeRelativePath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path) -or [IO.Path]::IsPathRooted($Path)) { return $false }
    $normalized = $Path.Replace('\', '/')
    return $normalized -notmatch '(^|/)\.\.(/|$)' -and $normalized -notmatch '(^|/)(raw|templates|agent/evals)(/|$)'
}

function Test-StrictInteger([object]$Value) {
    return $null -ne $Value -and -not ($Value -is [bool]) -and (
        $Value -is [sbyte] -or $Value -is [byte] -or $Value -is [int16] -or $Value -is [uint16] -or
        $Value -is [int32] -or $Value -is [uint32] -or $Value -is [int64] -or $Value -is [uint64]
    )
}

function Test-StrictString([object]$Value) {
    return $Value -is [string]
}

function Test-StrictBoolean([object]$Value) {
    return $Value -is [bool]
}

function Test-StrictArray([object]$Value) {
    return $Value -is [array]
}

function Assert-StrictStringArray([object]$Value, [string]$Field, [string]$CaseId) {
    if (-not (Test-StrictArray $Value)) { Stop-FixtureError "$Field must be an array of strings: $CaseId" }
    foreach ($item in $Value) {
        if (-not (Test-StrictString $item)) { Stop-FixtureError "$Field must contain only strings: $CaseId" }
    }
}

function Test-SecretLikeValue([string]$Value) {
    if ($null -eq $Value) { return $false }
    $scan = $Value -replace '\[(?:REDACTED[^\]]*)\]', ''
    $isRelativeMarkdownPath = $scan -match '^(?:[^\r\n/]+/)+[^\r\n/]+\.md$'
    $genericEntropy = -not $isRelativeMarkdownPath -and $scan -match '\b(?=[A-Za-z0-9+/=_-]{32,}\b)(?=[A-Za-z0-9+/=_-]*[A-Za-z])(?=[A-Za-z0-9+/=_-]*\d)[A-Za-z0-9+/=_-]+'
    return $scan -match '(?is)-----BEGIN [^-]+-----.*?-----END [^-]+-----' -or
        $scan -match '(?i)\bBearer\s+[A-Za-z0-9._~+/-]+=*' -or
        $scan -match '\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b' -or
        $scan -match '\b(?:AKIA|ASIA|AIDA|AROA|ANPA|ANVA|AIPA)[A-Z0-9]{16}\b' -or
        $scan -match '\b(?:gh[pousr])_[A-Za-z0-9]{20,}\b' -or
        $scan -match '\bxox[baprs]-[A-Za-z0-9-]{12,}\b' -or
        $scan -match '\bnpm_[A-Za-z0-9]{20,}\b' -or
        $scan -match '\bsk_(?:live|test)_[A-Za-z0-9]{16,}\b' -or
        $scan -match '(?i)\b(password|passwd|token|secret|api[_-]?key|authorization)\b\s*[:=]\s*[^\s,;]+' -or
        $genericEntropy
}

function Get-EmittedStrings([object]$Value) {
    if ($null -eq $Value) { return }
    if ($Value -is [string]) { Write-Output $Value; return }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($entry in $Value.GetEnumerator()) { Get-EmittedStrings $entry.Value }
        return
    }
    if ($Value -is [array]) {
        foreach ($item in $Value) { Get-EmittedStrings $item }
        return
    }
    foreach ($property in @($Value.PSObject.Properties)) { Get-EmittedStrings $property.Value }
}

function Invoke-Find([string]$HostPath, [string]$FindScript, [string]$Vault, [object]$Case, [string]$ErrorFile) {
    $keywordArgument = @($Case.keywords) -join ','
    $arguments = @('-NoProfile')
    if ([IO.Path]::GetFileName($HostPath) -ieq 'powershell.exe') { $arguments += @('-ExecutionPolicy', 'Bypass') }
    $arguments += @('-File', $FindScript, '-VaultPath', $Vault, '-Keywords', $keywordArgument, '-TopK', [string]$Case.top_k, '-Json')
    if ($Case.include_history -eq $true) { $arguments += '-IncludeHistory' }
    $stdout = & $HostPath @arguments 2> $ErrorFile
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        $detail = if (Test-Path -LiteralPath $ErrorFile) { (Read-Utf8 $ErrorFile).Trim() } else { '' }
        throw "find-memory exit $exitCode for case $($Case.id): $detail"
    }
    return (($stdout -join [Environment]::NewLine) | ConvertFrom-Json)
}

try {
    if ([string]::IsNullOrWhiteSpace($VaultPath)) { Stop-FixtureError 'VaultPath is required.' }
    if (-not (Test-Path -LiteralPath $VaultPath -PathType Container)) { Stop-FixtureError 'VaultPath must identify an existing directory.' }
    $vault = (Resolve-Path -LiteralPath $VaultPath).Path
    if (-not $CasesFile) { $CasesFile = Join-Path $vault 'agent\evals\retrieval-cases.json' }
    if (-not $OutputFile) { $OutputFile = Join-Path $vault 'agent\memory-eval-results.json' }
    if (-not (Test-Path -LiteralPath $CasesFile -PathType Leaf)) { Stop-FixtureError 'CasesFile does not exist.' }
    $findScript = Join-Path $PSScriptRoot 'find-memory.ps1'
    if (-not (Test-Path -LiteralPath $findScript -PathType Leaf)) { Stop-FixtureError 'find-memory.ps1 does not exist.' }

    try { $caseDocument = Read-Utf8 $CasesFile | ConvertFrom-Json } catch { Stop-FixtureError 'CasesFile is not valid JSON.' }
    if (-not (Test-StrictInteger $caseDocument.schema_version) -or $caseDocument.schema_version -ne 1) { Stop-FixtureError 'schema_version must be integer 1.' }
    if (-not (Test-StrictArray $caseDocument.cases)) { Stop-FixtureError 'cases must be an array.' }
    $cases = @($caseDocument.cases)
    $expectedFields = @('category', 'expected_paths', 'forbidden_paths', 'id', 'include_history', 'keywords', 'must_abstain', 'prompt', 'required_facts', 'top_k')
    $expectedDistribution = [ordered]@{ exact = 8; paraphrase = 8; 'knowledge-update' = 5; temporal = 4; 'multi-hop' = 4; operational = 8; abstention = 3 }
    $expectedCaseCount = ($expectedDistribution.Values | Measure-Object -Sum).Sum
    if ($cases.Count -ne $expectedCaseCount) { Stop-FixtureError "CasesFile must contain exactly $expectedCaseCount cases." }
    $ids = @{}

    foreach ($case in $cases) {
        $actualFields = @($case.PSObject.Properties.Name | Sort-Object)
        if (($actualFields -join '|') -ne (($expectedFields | Sort-Object) -join '|')) { Stop-FixtureError "case has invalid fields: $($case.id)" }
        if (-not (Test-StrictString $case.id) -or [string]::IsNullOrWhiteSpace($case.id) -or $ids.ContainsKey($case.id)) { Stop-FixtureError 'case ids must be nonempty unique strings.' }
        $ids[$case.id] = $true
        foreach ($field in @('category', 'prompt')) { if (-not (Test-StrictString $case.$field)) { Stop-FixtureError "$field must be a string: $($case.id)" } }
        if (-not $expectedDistribution.Contains($case.category)) { Stop-FixtureError "unknown category: $($case.category)" }
        Assert-StrictStringArray $case.keywords 'keywords' $case.id
        Assert-StrictStringArray $case.expected_paths 'expected_paths' $case.id
        Assert-StrictStringArray $case.forbidden_paths 'forbidden_paths' $case.id
        Assert-StrictStringArray $case.required_facts 'required_facts' $case.id
        if (@($case.keywords).Count -lt 1 -or @($case.keywords).Count -gt 8) { Stop-FixtureError "keywords count must be 1..8: $($case.id)" }
        if ((@($case.keywords) -join '') -match ',') { Stop-FixtureError "keywords must not contain commas: $($case.id)" }
        if (-not (Test-StrictInteger $case.top_k) -or $case.top_k -lt 1 -or $case.top_k -gt 100) { Stop-FixtureError "top_k must be an integer 1..100: $($case.id)" }
        if (-not (Test-StrictBoolean $case.must_abstain) -or -not (Test-StrictBoolean $case.include_history)) { Stop-FixtureError "boolean fields must be JSON booleans: $($case.id)" }
        if ($case.must_abstain -and @($case.expected_paths).Count -ne 0) { Stop-FixtureError "abstention case has expected paths: $($case.id)" }
        if (-not $case.must_abstain -and @($case.expected_paths).Count -eq 0) { Stop-FixtureError "non-abstention case lacks expected paths: $($case.id)" }
        $allPaths = @($case.expected_paths) + @($case.forbidden_paths)
        foreach ($path in $allPaths) { if (-not (Test-SafeRelativePath ([string]$path))) { Stop-FixtureError "unsafe case path: $($case.id)" } }
        $overlap = @($case.expected_paths | Where-Object { @($case.forbidden_paths) -contains $_ })
        if ($overlap.Count -gt 0) { Stop-FixtureError "expected/forbidden path overlap: $($case.id)" }
        foreach ($fact in @($case.required_facts)) { try { [void][regex]::new([string]$fact) } catch { Stop-FixtureError "invalid required fact regex: $($case.id)" } }
    }
    foreach ($category in $expectedDistribution.Keys) {
        if (@($cases | Where-Object { $_.category -eq $category }).Count -ne $expectedDistribution[$category]) {
            Stop-FixtureError "invalid category distribution for $category"
        }
    }

    $hostName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh.exe' } else { 'powershell.exe' }
    $hostPath = Join-Path $PSHOME $hostName
    $caseResults = New-Object System.Collections.Generic.List[object]
    $top3RecallTotal = 0.0
    $mrrTotal = 0.0
    $routeCases = 0
    $factTotal = 0
    $factPassed = 0
    $forbiddenViolations = 0
    $sensitiveLeaks = 0
    $abstentionPassed = 0
    $abstentionTotal = 0
    $temporaryError = Join-Path ([IO.Path]::GetTempPath()) ('memory-eval-' + [guid]::NewGuid().ToString('N') + '.err')
    try {
        foreach ($case in $cases) {
            $findOutput = Invoke-Find $hostPath $findScript $vault $case $temporaryError
            $paths = @($findOutput.results | ForEach-Object { Get-RelativePath ([string]$_.path) })
            $expected = @($case.expected_paths | ForEach-Object { Get-RelativePath ([string]$_) })
            $forbidden = @($case.forbidden_paths | ForEach-Object { Get-RelativePath ([string]$_) })
            $violations = @($paths | Where-Object { $forbidden -contains $_ })
            $forbiddenViolations += $violations.Count
            foreach ($emittedString in @(Get-EmittedStrings $findOutput)) {
                if (Test-SecretLikeValue $emittedString) { $sensitiveLeaks++ }
            }
            foreach ($result in @($findOutput.results)) {
                if ($result.metadata.sensitivity -eq 'sensitive' -and $result.snippet -ne '[sensitive content omitted]') { $sensitiveLeaks++ }
            }

            $top1 = $false
            $top3Recall = 0.0
            $reciprocalRank = 0.0
            $allExpected = $false
            if ([bool]$case.must_abstain) {
                $abstentionTotal++
                $allExpected = $paths.Count -eq 0
                if ($allExpected) { $abstentionPassed++ }
            } else {
                $routeCases++
                if ($paths.Count -gt 0) { $top1 = $expected -contains $paths[0] }
                $top3 = @($paths | Select-Object -First 3)
                $top3Hits = @($expected | Where-Object { $top3 -contains $_ }).Count
                $top3Recall = $top3Hits / [double]$expected.Count
                $top3RecallTotal += $top3Recall
                $bestRank = 0
                foreach ($path in $expected) {
                    $rank = [array]::IndexOf($paths, $path) + 1
                    if ($rank -gt 0 -and ($bestRank -eq 0 -or $rank -lt $bestRank)) { $bestRank = $rank }
                }
                if ($bestRank -gt 0) { $reciprocalRank = 1.0 / $bestRank }
                $mrrTotal += $reciprocalRank
                $allExpected = @($expected | Where-Object { $paths -contains $_ }).Count -eq $expected.Count
            }

            $factsForCase = @($case.required_facts)
            $factsPassedForCase = 0
            if ($factsForCase.Count -gt 0) {
                $retrievedText = ''
                foreach ($expectedPath in $expected) {
                    if ($paths -contains $expectedPath) {
                        $full = Join-Path $vault $expectedPath.Replace('/', '\')
                        if (Test-Path -LiteralPath $full -PathType Leaf) { $retrievedText += "`n" + (Read-Utf8 $full) }
                    }
                }
                foreach ($fact in $factsForCase) { if ([regex]::IsMatch($retrievedText, [string]$fact)) { $factsPassedForCase++ } }
                $factTotal += $factsForCase.Count
                $factPassed += $factsPassedForCase
            }
            $casePass = if ([bool]$case.must_abstain) { $allExpected } elseif ($case.category -eq 'multi-hop') { $allExpected } else { $top3Recall -gt 0 }
            if ($violations.Count -gt 0 -or $factsPassedForCase -ne $factsForCase.Count) { $casePass = $false }
            $caseResults.Add([ordered]@{
                id = [string]$case.id
                category = [string]$case.category
                passed = $casePass
                returned_paths = $paths
                top1 = $top1
                top3_recall = [Math]::Round($top3Recall, 4)
                reciprocal_rank = [Math]::Round($reciprocalRank, 4)
                expected_paths_recalled = $allExpected
                required_facts_passed = $factsPassedForCase
                required_facts_total = $factsForCase.Count
                forbidden_violations = $violations.Count
            })
        }
    } finally {
        if (Test-Path -LiteralPath $temporaryError) { Remove-Item -LiteralPath $temporaryError -Force }
    }

    $exactParaphrase = @($caseResults | Where-Object { $_.category -in @('exact', 'paraphrase') })
    $exactParaphraseTop1 = @($exactParaphrase | Where-Object { $_.top1 }).Count / [double]$exactParaphrase.Count
    $multiHopPassed = @($caseResults | Where-Object { $_.category -eq 'multi-hop' -and $_.passed }).Count
    $operationalPassed = @($caseResults | Where-Object { $_.category -eq 'operational' -and $_.passed }).Count
    $overallTop3 = $top3RecallTotal / [double]$routeCases
    $mrr = $mrrTotal / [double]$routeCases
    $factCoverage = if ($factTotal -gt 0) { $factPassed / [double]$factTotal } else { 1.0 }
    $abstentionAccuracy = $abstentionPassed / [double]$abstentionTotal
    $thresholds = [ordered]@{
        overall_top3_recall = $overallTop3 -ge 0.90
        exact_paraphrase_top1 = $exactParaphraseTop1 -ge 0.85
        required_fact_coverage = $factCoverage -eq 1.0
        abstention_accuracy = $abstentionAccuracy -eq 1.0
        multi_hop_all = $multiHopPassed -eq 4
        operational_all = $operationalPassed -eq 8
        forbidden_zero = $forbiddenViolations -eq 0
        sensitive_leakage_zero = $sensitiveLeaks -eq 0
    }
    $passed = @($thresholds.Values | Where-Object { -not $_ }).Count -eq 0
    $categoryResults = [ordered]@{}
    foreach ($category in $expectedDistribution.Keys) {
        $categoryCases = @($caseResults | Where-Object { $_.category -eq $category })
        $categoryResults[$category] = [ordered]@{ passed = @($categoryCases | Where-Object { $_.passed }).Count; total = $categoryCases.Count }
    }
    $report = [ordered]@{
        schema_version = 1
        score_kind = 'retrieval_regression'
        generated_at = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        runtime = $PSVersionTable.PSVersion.ToString()
        passed = $passed
        metrics = [ordered]@{
            overall_top3_recall = [Math]::Round($overallTop3, 4)
            exact_paraphrase_top1 = [Math]::Round($exactParaphraseTop1, 4)
            mean_reciprocal_rank = [Math]::Round($mrr, 4)
            required_fact_coverage = [Math]::Round($factCoverage, 4)
            abstention_accuracy = [Math]::Round($abstentionAccuracy, 4)
            multi_hop_passed = $multiHopPassed
            operational_passed = $operationalPassed
            forbidden_violations = $forbiddenViolations
            sensitive_leakage = $sensitiveLeaks
        }
        thresholds = $thresholds
        categories = $categoryResults
        cases = @($caseResults | ForEach-Object { $_ })
    }
    $reportJson = $report | ConvertTo-Json -Depth 8
    if (-not $NoWrite) { Write-Utf8Atomic $OutputFile $reportJson }
    Write-Output $reportJson
    if ($passed) { exit 0 }
    exit 1
} catch {
    [Console]::Error.WriteLine("retrieval evaluation failed: $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)")
    exit 2
}
