[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$ReportsPath = (Join-Path $RepositoryRoot 'reports'),
    [switch]$SelfTest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$riskNames = @{ 0 = 'Informational'; 1 = 'Low'; 2 = 'Medium'; 3 = 'High' }
$riskCodes = @{ Informational = 0; Low = 1; Medium = 2; High = 3 }

function Get-OptionalValue {
    param([object]$Object, [string]$Name)

    if ($null -ne $Object -and $Object.PSObject.Properties.Name -contains $Name) {
        return $Object.$Name
    }
    return $null
}

function Get-StatusMap {
    param([object[]]$Inventory)

    $map = @{}
    foreach ($entry in @($Inventory)) {
        $status = Get-OptionalValue -Object $entry -Name 'status'
        if ($null -eq $status -or [int]$status -le 0) { continue }
        $url = [string]$entry.url
        if (-not $map.ContainsKey($url)) {
            $map[$url] = [System.Collections.Generic.HashSet[int]]::new()
        }
        $null = $map[$url].Add([int]$status)
    }
    return $map
}

function Test-SuppressionMatch {
    param([object]$Suppression, [string]$RuleId, [string]$AlertName, [int]$RiskCode, [string]$Uri, [string]$Evidence, [hashtable]$StatusMap)

    if ([string]$Suppression.ruleId -cne $RuleId) { return $false }
    # Rules such as 10055 raise several alerts; a disposition that names one matches only that alert.
    $recordedAlertName = Get-OptionalValue -Object $Suppression -Name 'alertName'
    if ($null -ne $recordedAlertName -and [string]$recordedAlertName -cne $AlertName) { return $false }
    if ($riskCodes[[string]$Suppression.risk] -ne $RiskCode) { return $false }
    if (-not [regex]::IsMatch($Uri, [string]$Suppression.urlRegex, [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)) { return $false }

    $evidenceRegex = Get-OptionalValue -Object $Suppression -Name 'evidenceRegex'
    if ($null -ne $evidenceRegex -and -not [regex]::IsMatch($Evidence, [string]$evidenceRegex, [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)) {
        return $false
    }

    # A status-constrained disposition matches only when every recorded response for the URL had that status.
    $httpStatus = Get-OptionalValue -Object $Suppression -Name 'httpStatus'
    if ($null -ne $httpStatus) {
        if (-not $StatusMap.ContainsKey($Uri)) { return $false }
        foreach ($status in $StatusMap[$Uri]) {
            if ($status -ne [int]$httpStatus) { return $false }
        }
    }
    return $true
}

function Get-TargetFindings {
    param([object]$Target, [object]$Report, [object[]]$Inventory, [object]$Dispositions)

    $statusMap = Get-StatusMap -Inventory $Inventory
    $minimumRisk = $riskCodes[[string]$Dispositions.futureEnforcement.minimumRisk]
    $findings = [System.Collections.Generic.List[object]]::new()

    foreach ($site in @(Get-OptionalValue -Object $Report -Name 'site')) {
        foreach ($alert in @(Get-OptionalValue -Object $site -Name 'alerts')) {
            if ($null -eq $alert) { continue }
            $ruleId = [string]$alert.pluginid
            $riskCode = [int]$alert.riskcode
            foreach ($instance in @(Get-OptionalValue -Object $alert -Name 'instances')) {
                if ($null -eq $instance) { continue }
                $uri = [string]$instance.uri
                $evidence = [string](Get-OptionalValue -Object $instance -Name 'evidence')
                $suppression = @($Dispositions.suppressions | Where-Object {
                        Test-SuppressionMatch -Suppression $_ -RuleId $ruleId -AlertName ([string]$alert.alert) -RiskCode $riskCode -Uri $uri -Evidence $evidence -StatusMap $statusMap
                    } | Select-Object -First 1)
                $suppressionId = if ($suppression.Count -eq 1) { [string]$suppression[0].id } else { $null }
                $findings.Add([pscustomobject][ordered]@{
                        target = [string]$Target.id
                        ruleId = $ruleId
                        rule = [string]$alert.alert
                        risk = $riskNames[$riskCode]
                        url = $uri
                        suppression = $suppressionId
                        blocking = ($null -eq $suppressionId -and $riskCode -ge $minimumRisk)
                    })
            }
        }
    }
    return , $findings
}

function Get-BlockingSummary {
    param([object[]]$Findings)

    # Logs name the target, rule and count only; URLs stay in the short-lived artifact.
    return @($Findings | Where-Object { $_.blocking } | Group-Object target, ruleId, rule, risk | ForEach-Object {
            $first = $_.Group[0]
            "$($first.target): $($_.Count) new unsuppressed $($first.risk) instance(s) of rule $($first.ruleId) ($($first.rule)); see findings.json in the workflow artifact."
        })
}

if ($SelfTest) {
    $selfTestFailures = [System.Collections.Generic.List[string]]::new()
    $dispositions = Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/baseline-dispositions.json') | ConvertFrom-Json
    $landing = [pscustomobject]@{ id = 'landing'; url = 'https://asibackbone.github.io/' }
    $framework = [pscustomobject]@{ id = 'framework'; url = 'https://asibackbone.github.io/AsiBackbone/' }

    function New-Report {
        param([object[]]$Alerts)
        return [pscustomobject]@{ site = @([pscustomobject]@{ '@name' = 'https://asibackbone.github.io'; alerts = @($Alerts) }) }
    }
    function New-Alert {
        param([string]$RuleId, [int]$RiskCode, [string]$Name, [object[]]$Instances)
        return [pscustomobject]@{ pluginid = $RuleId; riskcode = $RiskCode; alert = $Name; instances = @($Instances) }
    }
    function New-Instance {
        param([string]$Uri, [string]$Evidence = '')
        return [pscustomobject]@{ uri = $Uri; evidence = $Evidence }
    }

    $pagesCsp = "default-src 'none'; style-src 'unsafe-inline'; img-src data:; connect-src 'self'"
    $standardText = Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'LANDING-PAGE-STANDARD.md')
    $metaCsp = [regex]::Match($standardText, '(?s)### Content Security Policy.*?```text\r?\n(?<policy>[^\r\n]+)\r?\n```').Groups['policy'].Value
    if ([string]::IsNullOrWhiteSpace($metaCsp)) {
        $selfTestFailures.Add('Self-test could not read the shared Content Security Policy from LANDING-PAGE-STANDARD.md.')
    }
    $baselineReport = New-Report -Alerts @(
        (New-Alert '10055' 2 'CSP: Failure to Define Directive with No Fallback' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/' $metaCsp)))
        (New-Alert '10055' 2 'CSP: style-src unsafe-inline' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/' $metaCsp)))
        (New-Alert '10038' 2 'Content Security Policy (CSP) Header Not Set' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/')))
        (New-Alert '10020' 2 'Missing Anti-clickjacking Header' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/index.html')))
        (New-Alert '10098' 2 'Cross-Domain Misconfiguration' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/' 'Access-Control-Allow-Origin: *')))
        (New-Alert '10055' 2 'CSP: style-src unsafe-inline' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/;' $pagesCsp)))
        (New-Alert '10062' 3 'PII Disclosure' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/mutation/aspnetcore/index.html' '5000000000000000')))
        (New-Alert '10109' 0 'Modern Web Application' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/api/Example.html')))
    )
    $baselineInventory = @(
        [pscustomobject]@{ method = 'GET'; url = 'https://asibackbone.github.io/AsiBackbone/'; status = 200 }
        [pscustomobject]@{ method = 'GET'; url = 'https://asibackbone.github.io/AsiBackbone/;'; status = 404 }
    )

    $baselineFindings = Get-TargetFindings -Target $framework -Report $baselineReport -Inventory $baselineInventory -Dispositions $dispositions
    if (@($baselineFindings | Where-Object { $_.blocking }).Count -ne 0 -or @($baselineFindings | Where-Object { $null -eq $_.suppression }).Count -ne 0) {
        $selfTestFailures.Add("Self-test expected the recorded-baseline fixture to pass with every instance suppressed: $((Get-BlockingSummary -Findings $baselineFindings) -join '; ')")
    }

    $learning = [pscustomobject]@{ id = 'learning'; url = 'https://asibackbone.github.io/Learning/' }
    $articleUrl = $learning.url + 'articles/2026/useful-api-errors-without-exception-details.html'
    $articleReport = New-Report @((New-Alert '90022' 2 'Application Error Disclosure' @((New-Instance $articleUrl 'Internal Server Error'))))
    $articleOk = [pscustomobject]@{ method = 'GET'; url = $articleUrl; status = 200 }
    $articleError = [pscustomobject]@{ method = 'GET'; url = $articleUrl; status = 500 }
    $articleFindings = @(Get-TargetFindings -Target $learning -Report $articleReport -Inventory @($articleOk) -Dispositions $dispositions)
    if ($articleFindings.Count -ne 1 -or $articleFindings[0].suppression -cne 'learning-useful-api-errors-article') {
        $selfTestFailures.Add('Expected the quoted HTTP reason phrase on the API errors article to match its reviewed disposition.')
    }

    $blockingFixtures = [ordered]@{
        'the API errors article without a status' = @($learning, $articleReport, @())
        'the API errors article returning 500' = @($learning, $articleReport, @($articleError))
        'the API errors article with mixed statuses' = @($learning, $articleReport, @($articleOk, $articleError))
        'different error evidence on the API errors article' = @($learning, (New-Report @((New-Alert '90022' 2 'Application Error Disclosure' @((New-Instance $articleUrl 'Internal Server Error: unexpected exception'))))), @($articleOk))
        'a new Medium rule' = @($landing, (New-Report @((New-Alert '10202' 2 'Absence of Anti-CSRF Tokens' @((New-Instance 'https://asibackbone.github.io/'))))), @())
        'a new High rule' = @($landing, (New-Report @((New-Alert '40012' 3 'Cross Site Scripting (Reflected)' @((New-Instance 'https://asibackbone.github.io/'))))), @())
        'a baselined rule at a higher risk' = @($landing, (New-Report @((New-Alert '10021' 2 'X-Content-Type-Options Header Missing' @((New-Instance 'https://asibackbone.github.io/'))))), @())
        'a baselined rule on an unreviewed page' = @($landing, (New-Report @((New-Alert '90022' 2 'Application Error Disclosure' @((New-Instance 'https://asibackbone.github.io/Learning/index.html' 'Internal Server Error'))))), @())
        'a baselined rule with unreviewed evidence' = @($framework, (New-Report @((New-Alert '10062' 3 'PII Disclosure' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/mutation/aspnetcore/index.html' 'person@example.com'))))), @())
        'a platform 404 policy on a 200 page' = @($framework, (New-Report @((New-Alert '10055' 2 'CSP: style-src unsafe-inline' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/' $pagesCsp))))), $baselineInventory)
        'a platform 404 policy with no recorded status' = @($framework, (New-Report @((New-Alert '10055' 2 'CSP: style-src unsafe-inline' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/missing' $pagesCsp))))), $baselineInventory)
        'a site policy that drifts from the standard' = @($framework, (New-Report @((New-Alert '10055' 2 'CSP: style-src unsafe-inline' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/' ($metaCsp + "; script-src-elem 'unsafe-inline'")))))), $baselineInventory)
        'another CSP alert on the standard policy' = @($framework, (New-Report @((New-Alert '10055' 2 'CSP: Wildcard Directive' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/' $metaCsp))))), $baselineInventory)
        'a site-authored CSP on a 404 page' =@($framework, (New-Report @((New-Alert '10055' 2 'CSP: style-src unsafe-inline' @((New-Instance 'https://asibackbone.github.io/AsiBackbone/;' "default-src 'self'; style-src 'unsafe-inline'"))))), $baselineInventory)
    }
    foreach ($fixture in $blockingFixtures.GetEnumerator()) {
        $findings = Get-TargetFindings -Target $fixture.Value[0] -Report $fixture.Value[1] -Inventory $fixture.Value[2] -Dispositions $dispositions
        if (@($findings | Where-Object { $_.blocking }).Count -eq 0) {
            $selfTestFailures.Add("Self-test expected $($fixture.Key) to be a blocking finding.")
        }
    }

    $lowReport = New-Report @((New-Alert '10037' 1 'Server Leaks Information via X-Powered-By' @((New-Instance 'https://asibackbone.github.io/'))))
    $lowFindings = Get-TargetFindings -Target $landing -Report $lowReport -Inventory @() -Dispositions $dispositions
    if (@($lowFindings | Where-Object { $_.blocking }).Count -ne 0 -or @($lowFindings).Count -ne 1) {
        $selfTestFailures.Add('Self-test expected a new Low finding to be recorded without blocking.')
    }

    if ($selfTestFailures.Count -gt 0) {
        $selfTestFailures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
        exit 1
    }
    Write-Host 'Passive ZAP findings enforcement self-test passed.'
    exit 0
}

$dispositions = Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/baseline-dispositions.json') | ConvertFrom-Json
$enforcing = $dispositions.mode -ceq 'enforce' -and $dispositions.futureEnforcement.enabled -eq $true
$targets = @(Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/targets.json') | ConvertFrom-Json | Select-Object -ExpandProperty targets)
$failures = [System.Collections.Generic.List[string]]::new()
$allFindings = [System.Collections.Generic.List[object]]::new()
$rows = [System.Collections.Generic.List[string]]::new()
$rows.Add('| Target | Alert instances | Suppressed by baseline | New Medium/High | New Low/Informational |')
$rows.Add('| --- | ---: | ---: | ---: | ---: |')

foreach ($target in $targets) {
    $targetDirectory = Join-Path $ReportsPath $target.id
    $reportPath = Join-Path $targetDirectory 'zap-report.json'
    $inventoryPath = Join-Path $targetDirectory 'request-inventory.json'
    if (-not (Test-Path -LiteralPath $reportPath -PathType Leaf) -or -not (Test-Path -LiteralPath $inventoryPath -PathType Leaf)) {
        $failures.Add("$($target.id) has no JSON report or request inventory, so its findings cannot be compared with the baseline.")
        $rows.Add("| $($target.name) | - | - | - | - |")
        continue
    }

    $report = Get-Content -Raw -LiteralPath $reportPath | ConvertFrom-Json
    $inventory = @(Get-Content -Raw -LiteralPath $inventoryPath | ConvertFrom-Json)
    $findings = Get-TargetFindings -Target $target -Report $report -Inventory $inventory -Dispositions $dispositions
    foreach ($finding in $findings) { $allFindings.Add($finding) }

    $suppressed = @($findings | Where-Object { $null -ne $_.suppression }).Count
    $blocking = @($findings | Where-Object { $_.blocking }).Count
    $unreviewedLow = @($findings | Where-Object { $null -eq $_.suppression -and -not $_.blocking }).Count
    $rows.Add("| $($target.name) | $($findings.Count) | $suppressed | $blocking | $unreviewedLow |")
    foreach ($message in Get-BlockingSummary -Findings $findings) { $failures.Add($message) }
}

$usedSuppressions = @($allFindings | Where-Object { $null -ne $_.suppression } | ForEach-Object { $_.suppression } | Sort-Object -Unique)
$unusedSuppressions = @($dispositions.suppressions | Where-Object { $usedSuppressions -cnotcontains $_.id } | ForEach-Object { $_.id })

if (-not (Test-Path -LiteralPath $ReportsPath -PathType Container)) {
    $null = New-Item -ItemType Directory -Path $ReportsPath
}
$allFindings | ConvertTo-Json -Depth 4 -AsArray | Set-Content -LiteralPath (Join-Path $ReportsPath 'findings.json') -Encoding utf8

$modeText = if ($enforcing) {
    'Enforcing: the run fails on any new unsuppressed Medium or High alert. Low and Informational alerts are reported only.'
}
else {
    'Report-only: new alerts are reported but do not fail the run.'
}
$summary = @(
    ''
    '### Baseline comparison'
    ''
    "$modeText Dispositions are recorded in ``zap/baseline-dispositions.json``."
    ''
) + $rows
if ($unusedSuppressions.Count -gt 0) {
    $summary += @('', "Dispositions not observed in this run (check their review condition): $($unusedSuppressions -join ', ').")
}
$summaryPath = Join-Path $ReportsPath 'baseline-comparison.md'
$summary | Set-Content -LiteralPath $summaryPath -Encoding utf8
if ($env:GITHUB_STEP_SUMMARY) {
    $summary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
}

if ($failures.Count -gt 0) {
    if ($enforcing) {
        $failures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
        exit 1
    }
    $failures | ForEach-Object { Write-Warning $_ }
}

Write-Host "Passive ZAP baseline comparison completed for $($targets.Count) targets."
