[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$SelfTest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$expectedTargets = [ordered]@{
    landing = @('Organization landing page', 'https://asibackbone.github.io/', '^https://asibackbone\.github\.io/.*$', '^(?!https://asibackbone\.github\.io/).*$|^https://asibackbone\.github\.io/(?:Learning|AsiBackbone|NetCoreApplicationTemplate|ReferenceApplication)/.*$')
    learning = @('Learning documentation', 'https://asibackbone.github.io/Learning/', '^https://asibackbone\.github\.io/Learning/.*$', '^(?!https://asibackbone\.github\.io/Learning/).*$')
    framework = @('AsiBackbone documentation', 'https://asibackbone.github.io/AsiBackbone/', '^https://asibackbone\.github\.io/AsiBackbone/.*$', '^(?!https://asibackbone\.github\.io/AsiBackbone/).*$')
    template = @('.NET Core Application Template documentation', 'https://asibackbone.github.io/NetCoreApplicationTemplate/', '^https://asibackbone\.github\.io/NetCoreApplicationTemplate/.*$', '^(?!https://asibackbone\.github\.io/NetCoreApplicationTemplate/).*$')
    reference = @('Reference Application documentation', 'https://asibackbone.github.io/ReferenceApplication/', '^https://asibackbone\.github\.io/ReferenceApplication/.*$', '^(?!https://asibackbone\.github\.io/ReferenceApplication/).*$')
}

$approvedOwners = @(
    'AsiBackbone/.github'
    'AsiBackbone/asibackbone.github.io'
    'AsiBackbone/Learning'
    'AsiBackbone/AsiBackbone'
    'AsiBackbone/NetCoreApplicationTemplate'
    'AsiBackbone/ReferenceApplication'
)

function Test-TargetManifest {
    param([object]$Manifest, [System.Collections.Generic.List[string]]$Failures)

    $targets = @($Manifest.targets)
    if ($targets.Count -ne $expectedTargets.Count) {
        $Failures.Add("zap/targets.json must contain exactly $($expectedTargets.Count) targets; found $($targets.Count).")
    }

    foreach ($expected in $expectedTargets.GetEnumerator()) {
        $matches = @($targets | Where-Object { $_.id -eq $expected.Key })
        if ($matches.Count -ne 1) {
            $Failures.Add("zap/targets.json must contain the '$($expected.Key)' target exactly once.")
            continue
        }

        $target = $matches[0]
        $properties = @('name', 'url', 'includeRegex', 'excludeRegex')
        for ($index = 0; $index -lt $properties.Count; $index++) {
            $property = $properties[$index]
            if ($target.$property -cne $expected.Value[$index]) {
                $Failures.Add("Target '$($expected.Key)' has unapproved $property '$($target.$property)'.")
            }
        }
    }

    foreach ($target in $targets) {
        if (-not $expectedTargets.Contains($target.id)) {
            $Failures.Add("zap/targets.json contains unapproved target '$($target.id)' ($($target.url)).")
        }
    }
}

function Test-AutomationPlan {
    param([string]$Plan, [System.Collections.Generic.List[string]]$Failures)

    $required = @(
        'type: passiveScan-config', 'scanOnlyInScope: true', 'type: spider',
        'postForm: false', 'processForm: false', 'acceptCookies: false',
        'parseRobotsTxt: false', 'parseSitemapXml: false', 'threadCount: 1',
        'type: passiveScan-wait', 'template: traditional-json',
        'template: traditional-html', '${TARGET_INCLUDE_REGEX}',
        '${TARGET_EXCLUDE_REGEX}', 'maxDuration: 360', 'type: export',
        'request-history.har', 'site-tree.yaml'
    )
    foreach ($text in $required) {
        if (-not $Plan.Contains($text, [StringComparison]::Ordinal)) {
            $Failures.Add("zap/passive-baseline.yaml is missing required passive-scan content: $text")
        }
    }

    $forbiddenPatterns = [ordered]@{
        '(?im)^\s*-?\s*type:\s*(?:activeScan|activeScan-config|ajaxSpider|clientSpider|openapi|graphql)\b' = 'an active, browser, or API scan job'
        '(?im)^\s*(?:postForm|processForm|acceptCookies):\s*true\s*$' = 'form submission, form processing, or cookie acceptance'
        '(?im)^\s*authentication:\s*$|^\s*users:\s*$' = 'authentication'
        '(?im)^\s*method:\s*(?:POST|PUT|PATCH|DELETE)\s*$' = 'a state-changing HTTP method'
        '(?im)^\s*(?:attackMode|activeScan):\s*true\s*$' = 'an active-scan capability'
    }
    foreach ($entry in $forbiddenPatterns.GetEnumerator()) {
        if ($Plan -match $entry.Key) {
            $Failures.Add("zap/passive-baseline.yaml enables or declares $($entry.Value).")
        }
    }
}

$standardPolicySource = 'LANDING-PAGE-STANDARD.md#content-security-policy'

function Get-StandardCspPolicy {
    param([string]$Standard)

    $match = [regex]::Match($Standard, '(?s)### Content Security Policy.*?```text\r?\n(?<policy>[^\r\n]+)\r?\n```')
    if ($match.Success) { return $match.Groups['policy'].Value.Trim() }
    return $null
}

function Test-Dispositions {
    param([object]$Dispositions, [string]$CanonicalPolicy, [System.Collections.Generic.List[string]]$Failures)

    $enforcing = $Dispositions.mode -ceq 'enforce'
    if (-not $enforcing -and $Dispositions.mode -cne 'report-only') {
        $Failures.Add("zap/baseline-dispositions.json mode must be 'report-only' or 'enforce'; found '$($Dispositions.mode)'.")
    }
    if ($Dispositions.futureEnforcement.enabled -ne $enforcing) {
        $Failures.Add("futureEnforcement.enabled must be true exactly when mode is 'enforce'.")
    }
    if ($Dispositions.futureEnforcement.minimumRisk -cne 'Medium' -or $Dispositions.futureEnforcement.newFindingsOnly -ne $true) {
        $Failures.Add('Enforcement must be limited to new unsuppressed Medium/High findings.')
    }

    $suppressions = @($Dispositions.suppressions)
    if ($enforcing) {
        $review = if ($Dispositions.PSObject.Properties.Name -contains 'baselineReview') { $Dispositions.baselineReview } else { $null }
        foreach ($property in @('issue', 'sourceRun', 'scannerVersion', 'reviewedUtc')) {
            if ($null -eq $review -or -not ($review.PSObject.Properties.Name -contains $property) -or [string]::IsNullOrWhiteSpace($review.$property)) {
                $Failures.Add("Enforcement requires a recorded baseline review with $property.")
            }
        }
        if ($suppressions.Count -eq 0) {
            $Failures.Add('Enforcement requires the reviewed baseline dispositions to be recorded.')
        }
    }

    $originPrefix = '^https://asibackbone\.github\.io/'
    $originWide = '^https://asibackbone\.github\.io/.*$'
    $ids = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($suppression in $suppressions) {
        $names = @($suppression.PSObject.Properties.Name)
        $label = if ($names -contains 'id') { $suppression.id } else { '(unnamed)' }
        foreach ($property in @('id', 'ruleId', 'ruleName', 'risk', 'disposition', 'urlRegex', 'rationale', 'owner', 'reviewCondition')) {
            if (-not ($names -contains $property) -or [string]::IsNullOrWhiteSpace([string]$suppression.$property)) {
                $Failures.Add("Suppression '$label' must provide $property.")
            }
        }
        if ($names -contains 'id' -and -not $ids.Add([string]$suppression.id)) {
            $Failures.Add("Suppression id '$label' is not unique.")
        }
        if ($names -contains 'ruleId' -and [string]$suppression.ruleId -notmatch '^\d+$') {
            $Failures.Add("Suppression '$label' must name a numeric ZAP rule id.")
        }
        if ($names -contains 'risk' -and @('High', 'Medium', 'Low', 'Informational') -cnotcontains $suppression.risk) {
            $Failures.Add("Suppression '$label' has unknown risk '$($suppression.risk)'.")
        }
        if ($names -contains 'owner' -and $approvedOwners -cnotcontains $suppression.owner) {
            $Failures.Add("Suppression '$label' names unapproved owner '$($suppression.owner)'.")
        }

        foreach ($regexProperty in @('urlRegex', 'evidenceRegex')) {
            if ($names -contains $regexProperty) {
                try { $null = [regex]::new([string]$suppression.$regexProperty) }
                catch { $Failures.Add("Suppression '$label' has an invalid $regexProperty.") }
            }
        }
        if ($names -contains 'urlRegex') {
            $urlRegex = [string]$suppression.urlRegex
            if (-not $urlRegex.StartsWith($originPrefix, [StringComparison]::Ordinal) -or -not $urlRegex.EndsWith('$', [StringComparison]::Ordinal)) {
                $Failures.Add("Suppression '$label' urlRegex must be anchored to the published origin and end with `$.")
            }
        }
        if ($names -contains 'httpStatus' -and ($suppression.httpStatus -isnot [long] -and $suppression.httpStatus -isnot [int])) {
            $Failures.Add("Suppression '$label' httpStatus must be an integer.")
        }
        if ($names -contains 'alertName' -and [string]::IsNullOrWhiteSpace([string]$suppression.alertName)) {
            $Failures.Add("Suppression '$label' alertName must not be empty when present.")
        }

        # A disposition for the shared <meta> policy must accept exactly the policy text in the standard, so drift raises a new alert.
        if ($names -contains 'evidenceSource') {
            if ([string]$suppression.evidenceSource -cne $standardPolicySource) {
                $Failures.Add("Suppression '$label' evidenceSource must be '$standardPolicySource'.")
            }
            elseif ([string]::IsNullOrWhiteSpace($CanonicalPolicy)) {
                $Failures.Add("Suppression '$label' cites the shared Content Security Policy, but LANDING-PAGE-STANDARD.md does not define one.")
            }
            else {
                $expectedEvidence = '^' + [regex]::Escape($CanonicalPolicy) + '$'
                if (-not ($names -contains 'evidenceRegex') -or [string]$suppression.evidenceRegex -cne $expectedEvidence) {
                    $Failures.Add("Suppression '$label' evidenceRegex must be the exact, anchored policy text from $standardPolicySource.")
                }
            }
        }

        # Only GitHub Pages platform behavior may span the whole origin; content dispositions must name the evidence they accept.
        switch -CaseSensitive ([string]$suppression.disposition) {
            'platform-behavior' {
                if ([string]$suppression.owner -cne 'AsiBackbone/.github') {
                    $Failures.Add("Platform-behavior suppression '$label' must be owned by AsiBackbone/.github, which owns shared-origin publication policy.")
                }
                if ([string]$suppression.rationale -notmatch 'GitHub Pages') {
                    $Failures.Add("Platform-behavior suppression '$label' must explain the GitHub Pages behavior it records.")
                }
                if ([string]$suppression.rationale -match '(?i)\b(?:fixed|remediated|resolved)\b') {
                    $Failures.Add("Platform-behavior suppression '$label' must not describe GitHub Pages behavior as a source fix.")
                }
            }
            'false-positive' {
                if (-not ($names -contains 'evidenceRegex') -or [string]::IsNullOrWhiteSpace([string]$suppression.evidenceRegex)) {
                    $Failures.Add("False-positive suppression '$label' must constrain the accepted evidence with evidenceRegex.")
                }
                if ($names -contains 'urlRegex' -and [string]$suppression.urlRegex -ceq $originWide) {
                    $Failures.Add("False-positive suppression '$label' must not span the whole origin.")
                }
            }
            'expected-behavior' {
                if ($names -contains 'urlRegex' -and [string]$suppression.urlRegex -ceq $originWide) {
                    $Failures.Add("Expected-behavior suppression '$label' must not span the whole origin.")
                }
                if ($suppression.risk -cin @('High', 'Medium')) {
                    $Failures.Add("Expected-behavior suppression '$label' may only cover Low or Informational alerts.")
                }
            }
            'accepted-policy' {
                # A tradeoff recorded in a shared organization standard, tied to the standard's exact policy text and one named alert.
                if ([string]$suppression.owner -cne 'AsiBackbone/.github') {
                    $Failures.Add("Accepted-policy suppression '$label' must be owned by AsiBackbone/.github, which owns the shared standard.")
                }
                if (-not ($names -contains 'evidenceSource')) {
                    $Failures.Add("Accepted-policy suppression '$label' must cite the standard it accepts with evidenceSource.")
                }
                if (-not ($names -contains 'alertName')) {
                    $Failures.Add("Accepted-policy suppression '$label' must name the single alert it accepts with alertName.")
                }
                if ([string]$suppression.rationale -notmatch 'LANDING-PAGE-STANDARD\.md') {
                    $Failures.Add("Accepted-policy suppression '$label' rationale must name LANDING-PAGE-STANDARD.md.")
                }
            }
            default {
                $Failures.Add("Suppression '$label' has unknown disposition '$($suppression.disposition)'.")
            }
        }
    }
}

function Test-Workflow {
    param([string]$Workflow, [System.Collections.Generic.List[string]]$Failures)

    $required = @(
        'workflow_dispatch:', 'schedule:', 'permissions:', 'contents: read',
        'timeout-minutes: 40', 'ghcr.io/zaproxy/zaproxy@sha256:9624669db72f54d86c4b46a7064518bd9bf79d8c61a4c31befa9923489f328af',
        'ZAP_VERSION: 2.17.0', 'timeout --signal=TERM --kill-after=30s 7m docker run',
        '--user "$(id -u):$(id -g)"', '--env HOME=/tmp/zap-home',
        'Start-Sleep -Seconds 20', 'retention-days: 3',
        './scripts/Test-PassiveZapConfiguration.ps1', 'zap/targets.json',
        'zap/passive-baseline.yaml', 'Write-PassiveZapSummary.ps1',
        'zap.sh -cmd -silent -dir /tmp/zap-home -autorun', 'envsubst', './scripts/Test-PassiveZapRequests.ps1',
        './scripts/Test-PassiveZapFindings.ps1'
    )
    foreach ($text in $required) {
        if (-not $Workflow.Contains($text, [StringComparison]::Ordinal)) {
            $Failures.Add("Passive ZAP workflow is missing required boundary content: $text")
        }
    }
    foreach ($forbidden in @('pull_request:', 'pull_request_target:', 'issues: write', 'security-events: write', 'strategy:', 'matrix:', 'zaproxy/action-', 'zap-full-scan.py', 'zap-api-scan.py')) {
        if ($Workflow.Contains($forbidden, [StringComparison]::OrdinalIgnoreCase)) {
            $Failures.Add("Passive ZAP workflow contains forbidden content: $forbidden")
        }
    }
}

function Test-Configuration {
    param([string]$Root)

    $failures = [System.Collections.Generic.List[string]]::new()
    $paths = @{
        Targets = Join-Path $Root 'zap/targets.json'
        Plan = Join-Path $Root 'zap/passive-baseline.yaml'
        Dispositions = Join-Path $Root 'zap/baseline-dispositions.json'
        Workflow = Join-Path $Root '.github/workflows/passive-zap-review.yml'
        PublishedWorkflow = Join-Path $Root '.github/workflows/published-sites-validation.yml'
        Standard = Join-Path $Root 'LANDING-PAGE-STANDARD.md'
    }
    foreach ($path in $paths.GetEnumerator()) {
        if (-not (Test-Path -LiteralPath $path.Value -PathType Leaf)) {
            $failures.Add("Required passive ZAP file is missing: $($path.Value)")
        }
    }
    if ($failures.Count -gt 0) { return $failures }

    Test-TargetManifest -Manifest (Get-Content -Raw -LiteralPath $paths.Targets | ConvertFrom-Json) -Failures $failures
    Test-AutomationPlan -Plan (Get-Content -Raw -LiteralPath $paths.Plan) -Failures $failures
    $canonicalPolicy = Get-StandardCspPolicy -Standard (Get-Content -Raw -LiteralPath $paths.Standard)
    Test-Dispositions -Dispositions (Get-Content -Raw -LiteralPath $paths.Dispositions | ConvertFrom-Json) -CanonicalPolicy $canonicalPolicy -Failures $failures
    Test-Workflow -Workflow (Get-Content -Raw -LiteralPath $paths.Workflow) -Failures $failures

    $publishedWorkflow = Get-Content -Raw -LiteralPath $paths.PublishedWorkflow
    if (-not $publishedWorkflow.Contains('./scripts/Test-PublishedSites.ps1', [StringComparison]::Ordinal)) {
        $failures.Add('The independent published-sites validation workflow must remain intact.')
    }
    return $failures
}

if ($SelfTest) {
    $selfTestFailures = [System.Collections.Generic.List[string]]::new()
    $validManifest = Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/targets.json') | ConvertFrom-Json
    $validPlan = Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/passive-baseline.yaml')

    $externalManifest = $validManifest | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $externalManifest.targets[0].url = 'https://example.com/'
    $externalFailures = [System.Collections.Generic.List[string]]::new()
    Test-TargetManifest -Manifest $externalManifest -Failures $externalFailures
    if ($externalFailures.Count -eq 0) {
        $selfTestFailures.Add('Self-test expected an external target fixture to fail closed.')
    }

    $activeFailures = [System.Collections.Generic.List[string]]::new()
    Test-AutomationPlan -Plan ($validPlan + "`n  - type: activeScan`n") -Failures $activeFailures
    if ($activeFailures.Count -eq 0) {
        $selfTestFailures.Add('Self-test expected an active-scan fixture to fail closed.')
    }

    $validDispositionsJson = Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/baseline-dispositions.json')
    $canonicalPolicy = Get-StandardCspPolicy -Standard (Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'LANDING-PAGE-STANDARD.md'))
    if ([string]::IsNullOrWhiteSpace($canonicalPolicy)) {
        $selfTestFailures.Add('Self-test could not read the shared Content Security Policy from LANDING-PAGE-STANDARD.md.')
    }
    $validDispositionFailures = [System.Collections.Generic.List[string]]::new()
    Test-Dispositions -Dispositions ($validDispositionsJson | ConvertFrom-Json) -CanonicalPolicy $canonicalPolicy -Failures $validDispositionFailures
    if ($validDispositionFailures.Count -ne 0) {
        $selfTestFailures.Add("Self-test expected the recorded dispositions to pass: $($validDispositionFailures -join '; ')")
    }

    $dispositionFixtures = [ordered]@{
        'enforcement without enabling it' = { param($d) $d.futureEnforcement.enabled = $false }
        'enforcement without a recorded review' = { param($d) $d.PSObject.Properties.Remove('baselineReview') }
        'enforcement with no dispositions' = { param($d) $d.suppressions = @() }
        'enforcement below Medium risk' = { param($d) $d.futureEnforcement.minimumRisk = 'Low' }
        'a suppression without an owner' = { param($d) $d.suppressions[0].owner = '' }
        'a suppression without a review condition' = { param($d) $d.suppressions[0].PSObject.Properties.Remove('reviewCondition') }
        'an unapproved owner' = { param($d) $d.suppressions[0].owner = 'someone/else' }
        'an off-origin urlRegex' = { param($d) $d.suppressions[0].urlRegex = '^https://example\.com/.*$' }
        'an unanchored urlRegex' = { param($d) $d.suppressions[0].urlRegex = '.*' }
        'a platform disposition claiming a source fix' = { param($d) $d.suppressions[0].rationale = 'GitHub Pages header fixed in source.' }
        'a platform disposition without GitHub Pages rationale' = { param($d) $d.suppressions[0].rationale = 'Accepted.' }
        'an origin-wide false positive' = { param($d) ($d.suppressions | Where-Object { $_.disposition -ceq 'false-positive' } | Select-Object -First 1).urlRegex = '^https://asibackbone\.github\.io/.*$' }
        'a false positive without evidenceRegex' = { param($d) ($d.suppressions | Where-Object { $_.disposition -ceq 'false-positive' } | Select-Object -First 1).PSObject.Properties.Remove('evidenceRegex') }
        'an unknown disposition' = { param($d) $d.suppressions[0].disposition = 'accepted' }
        'a duplicate suppression id' = { param($d) $d.suppressions[1].id = $d.suppressions[0].id }
        'a meta-policy disposition that drifts from the standard' = { param($d) ($d.suppressions | Where-Object { $_.PSObject.Properties.Name -contains 'evidenceSource' } | Select-Object -First 1).evidenceRegex = '^default-src .*$' }
        'a meta-policy disposition citing another source' = { param($d) ($d.suppressions | Where-Object { $_.PSObject.Properties.Name -contains 'evidenceSource' } | Select-Object -First 1).evidenceSource = 'README.md' }
        'an accepted policy not owned by .github' = { param($d) ($d.suppressions | Where-Object { $_.disposition -ceq 'accepted-policy' } | Select-Object -First 1).owner = 'AsiBackbone/Learning' }
        'an accepted policy without a cited standard' = { param($d) ($d.suppressions | Where-Object { $_.disposition -ceq 'accepted-policy' } | Select-Object -First 1).PSObject.Properties.Remove('evidenceSource') }
        'an accepted policy without a named alert' = { param($d) ($d.suppressions | Where-Object { $_.disposition -ceq 'accepted-policy' } | Select-Object -First 1).PSObject.Properties.Remove('alertName') }
        'an accepted policy whose rationale omits the standard' = { param($d) ($d.suppressions | Where-Object { $_.disposition -ceq 'accepted-policy' } | Select-Object -First 1).rationale = 'Accepted tradeoff.' }
        'an empty alert name' = { param($d) ($d.suppressions | Where-Object { $_.PSObject.Properties.Name -contains 'alertName' } | Select-Object -First 1).alertName = ' ' }
    }
    foreach ($fixture in $dispositionFixtures.GetEnumerator()) {
        $mutated = $validDispositionsJson | ConvertFrom-Json
        & $fixture.Value $mutated
        $fixtureFailures = [System.Collections.Generic.List[string]]::new()
        Test-Dispositions -Dispositions $mutated -CanonicalPolicy $canonicalPolicy -Failures $fixtureFailures
        if ($fixtureFailures.Count -eq 0) {
            $selfTestFailures.Add("Self-test expected $($fixture.Key) to fail closed.")
        }
    }

    if ($selfTestFailures.Count -gt 0) {
        $selfTestFailures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
        exit 1
    }
    Write-Host 'Passive ZAP configuration validator self-test passed.'
    exit 0
}

$configurationFailures = @(Test-Configuration -Root $RepositoryRoot)
if ($configurationFailures.Count -gt 0) {
    $configurationFailures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
    exit 1
}

Write-Host 'Passive ZAP configuration contract passed.'
