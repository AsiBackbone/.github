[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [switch]$SelfTest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$expectedTargets = [ordered]@{
    landing = @('Organization landing page', 'https://asibackbone.github.io/', '^https://asibackbone\.github\.io/.*$', '^(?!https://asibackbone\.github\.io/).*$')
    learning = @('Learning documentation', 'https://asibackbone.github.io/Learning/', '^https://asibackbone\.github\.io/Learning/.*$', '^(?!https://asibackbone\.github\.io/Learning/).*$')
    framework = @('AsiBackbone documentation', 'https://asibackbone.github.io/AsiBackbone/', '^https://asibackbone\.github\.io/AsiBackbone/.*$', '^(?!https://asibackbone\.github\.io/AsiBackbone/).*$')
    template = @('.NET Core Application Template documentation', 'https://asibackbone.github.io/NetCoreApplicationTemplate/', '^https://asibackbone\.github\.io/NetCoreApplicationTemplate/.*$', '^(?!https://asibackbone\.github\.io/NetCoreApplicationTemplate/).*$')
    reference = @('Reference Application documentation', 'https://asibackbone.github.io/ReferenceApplication/', '^https://asibackbone\.github\.io/ReferenceApplication/.*$', '^(?!https://asibackbone\.github\.io/ReferenceApplication/).*$')
}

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

function Test-Dispositions {
    param([object]$Dispositions, [System.Collections.Generic.List[string]]$Failures)

    if ($Dispositions.mode -cne 'report-only' -or $Dispositions.futureEnforcement.enabled -ne $false) {
        $Failures.Add('zap/baseline-dispositions.json must remain report-only until reviewed baseline triage is recorded.')
    }
    if ($Dispositions.futureEnforcement.minimumRisk -cne 'Medium' -or $Dispositions.futureEnforcement.newFindingsOnly -ne $true) {
        $Failures.Add('Future enforcement must be limited to new unsuppressed Medium/High findings.')
    }
    foreach ($suppression in @($Dispositions.suppressions)) {
        foreach ($property in @('ruleId', 'urlRegex', 'rationale', 'owner', 'reviewCondition')) {
            if (-not ($suppression.PSObject.Properties.Name -contains $property) -or [string]::IsNullOrWhiteSpace($suppression.$property)) {
                $Failures.Add("Every suppression must provide $property.")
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
        'zap.sh -cmd -silent -dir /tmp/zap-home -autorun', 'envsubst', './scripts/Test-PassiveZapRequests.ps1'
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
    }
    foreach ($path in $paths.GetEnumerator()) {
        if (-not (Test-Path -LiteralPath $path.Value -PathType Leaf)) {
            $failures.Add("Required passive ZAP file is missing: $($path.Value)")
        }
    }
    if ($failures.Count -gt 0) { return $failures }

    Test-TargetManifest -Manifest (Get-Content -Raw -LiteralPath $paths.Targets | ConvertFrom-Json) -Failures $failures
    Test-AutomationPlan -Plan (Get-Content -Raw -LiteralPath $paths.Plan) -Failures $failures
    Test-Dispositions -Dispositions (Get-Content -Raw -LiteralPath $paths.Dispositions | ConvertFrom-Json) -Failures $failures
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
