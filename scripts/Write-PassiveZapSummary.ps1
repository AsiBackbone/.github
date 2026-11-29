[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$ReportsPath = (Join-Path $RepositoryRoot 'reports')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$targets = @(Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/targets.json') | ConvertFrom-Json | Select-Object -ExpandProperty targets)
$rows = [System.Collections.Generic.List[string]]::new()
$failures = [System.Collections.Generic.List[string]]::new()
$rows.Add('| Target | High | Medium | Low | Informational | Scan status |')
$rows.Add('| --- | ---: | ---: | ---: | ---: | --- |')

foreach ($target in $targets) {
    $targetDirectory = Join-Path $ReportsPath $target.id
    $metadataPath = Join-Path $targetDirectory 'metadata.json'
    $reportPath = Join-Path $targetDirectory 'zap-report.json'
    if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf) -or -not (Test-Path -LiteralPath $reportPath -PathType Leaf)) {
        $rows.Add("| $($target.name) | - | - | - | - | Incomplete |")
        $failures.Add("$($target.id) did not produce both metadata and JSON report files.")
        continue
    }

    $metadata = Get-Content -Raw -LiteralPath $metadataPath | ConvertFrom-Json
    $report = Get-Content -Raw -LiteralPath $reportPath | ConvertFrom-Json
    if ($metadata.target -cne $target.url) {
        $failures.Add("$($target.id) metadata names unapproved target '$($metadata.target)'.")
    }

    $alerts = @()
    foreach ($site in @($report.site)) {
        $siteName = [string]$site.'@name'
        $siteUri = [uri]$siteName
        $targetUri = [uri]$target.url
        if ($siteUri.Scheme -cne $targetUri.Scheme -or $siteUri.Authority -cne $targetUri.Authority) {
            $failures.Add("$($target.id) report contains off-scope site '$siteName'.")
        }
        $alerts += @($site.alerts)
    }

    foreach ($alert in $alerts) {
        foreach ($instance in @($alert.instances)) {
            $observedUri = [string]$instance.uri
            if (-not $observedUri.StartsWith($target.url, [StringComparison]::Ordinal)) {
                $failures.Add("$($target.id) report contains an alert instance outside its intended path: '$observedUri'.")
            }
        }
    }

    $counts = @{}
    foreach ($riskCode in 0..3) {
        $counts[$riskCode] = @($alerts | Where-Object { [int]$_.riskcode -eq $riskCode }).Count
    }
    $status = if ([int]$metadata.exitCode -eq 0) { 'Reported' } else { "Scanner error ($($metadata.exitCode))" }
    $rows.Add("| $($target.name) | $($counts[3]) | $($counts[2]) | $($counts[1]) | $($counts[0]) | $status |")
}

$summary = @(
    '## Passive OWASP ZAP review'
    ''
    'Passive results for all alerts, before baseline comparison. Detailed evidence is restricted to the short-lived workflow artifact; review it before public disclosure.'
    ''
) + $rows
$summaryPath = Join-Path $ReportsPath 'summary.md'
$summary | Set-Content -LiteralPath $summaryPath -Encoding utf8
if ($env:GITHUB_STEP_SUMMARY) {
    $summary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
    exit 1
}

Write-Host "Wrote consolidated passive ZAP summary to $summaryPath."
