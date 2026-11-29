[CmdletBinding()]
param(
    [string]$RepositoryRoot = (Split-Path -Parent $PSScriptRoot),
    [string]$ReportsPath = (Join-Path $RepositoryRoot 'reports'),
    [switch]$KeepHar,
    [switch]$SelfTest
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$allowedMethods = @('GET', 'HEAD')

function Test-TargetRequests {
    param(
        [object]$Target,
        [object]$Har,
        [string[]]$SiteTreeUrls,
        [string[]]$SiteTreeMethods = @(),
        [System.Collections.Generic.List[string]]$Failures
    )

    $inventory = [System.Collections.Generic.List[object]]::new()
    # A target's excludeRegex (for example, the documentation paths excluded from the landing crawl) is part of its boundary.
    $excludeRegex = if ($Target.PSObject.Properties.Name -contains 'excludeRegex') { [string]$Target.excludeRegex } else { $null }
    $entries = @()
    if ($null -ne $Har -and $Har.PSObject.Properties.Name -contains 'log' -and $Har.log.PSObject.Properties.Name -contains 'entries') {
        $entries = @($Har.log.entries)
    }
    if ($entries.Count -eq 0) {
        $Failures.Add("$($Target.id) request history is empty; the scan did not demonstrably reach its target.")
    }

    foreach ($entry in $entries) {
        $method = [string]$entry.request.method
        $url = [string]$entry.request.url
        $status = if ($entry.PSObject.Properties.Name -contains 'response' -and $null -ne $entry.response) { $entry.response.status } else { $null }

        if ($allowedMethods -cnotcontains $method) {
            $Failures.Add("$($Target.id) sent non-read-only method '$method' to '$url'.")
        }
        if (-not $url.StartsWith($Target.url, [StringComparison]::Ordinal)) {
            $Failures.Add("$($Target.id) sent a request outside its intended origin and path: '$url'.")
        }
        elseif ($excludeRegex -and [regex]::IsMatch($url, $excludeRegex)) {
            $Failures.Add("$($Target.id) sent a request to an excluded path: '$url'.")
        }
        $hasBody = $entry.request.PSObject.Properties.Name -contains 'postData' -and
            $null -ne $entry.request.postData -and
            $entry.request.postData.PSObject.Properties.Name -contains 'text' -and
            -not [string]::IsNullOrEmpty([string]$entry.request.postData.text)
        if ($hasBody) {
            $Failures.Add("$($Target.id) sent a request body to '$url'.")
        }
        $inventory.Add([ordered]@{ method = $method; url = $url; status = $status })
    }

    if (@($SiteTreeUrls).Count -eq 0) {
        $Failures.Add("$($Target.id) site tree is empty.")
    }
    foreach ($siteTreeUrl in @($SiteTreeUrls)) {
        if (-not $siteTreeUrl.StartsWith($Target.url, [StringComparison]::Ordinal)) {
            $Failures.Add("$($Target.id) site tree contains an unauthorized node: '$siteTreeUrl'.")
        }
        elseif ($excludeRegex -and [regex]::IsMatch($siteTreeUrl, $excludeRegex)) {
            $Failures.Add("$($Target.id) site tree contains an excluded node: '$siteTreeUrl'.")
        }
    }
    foreach ($siteTreeMethod in @($SiteTreeMethods)) {
        if ($allowedMethods -cnotcontains $siteTreeMethod) {
            $Failures.Add("$($Target.id) site tree records non-read-only method '$siteTreeMethod'.")
        }
    }

    return , $inventory
}

function Read-SiteTreeValues {
    param([string]$Path, [string]$Key)

    # The sites-tree YAML export records each node's url and method; only those keys are needed.
    $values = [System.Collections.Generic.List[string]]::new()
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -match "^\s*(?:-\s*)?$([regex]::Escape($Key)):\s*(?<value>.+?)\s*$") {
            $values.Add($Matches.value.Trim('"', "'"))
        }
    }
    return , $values.ToArray()
}

if ($SelfTest) {
    $target = [pscustomobject]@{ id = 'learning'; url = 'https://asibackbone.github.io/Learning/' }
    $selfTestFailures = [System.Collections.Generic.List[string]]::new()

    $validHar = [pscustomobject]@{ log = [pscustomobject]@{ entries = @(
        [pscustomobject]@{ request = [pscustomobject]@{ method = 'GET'; url = 'https://asibackbone.github.io/Learning/' }; response = [pscustomobject]@{ status = 200 } }
    ) } }
    $validTree = @('https://asibackbone.github.io/Learning/', 'https://asibackbone.github.io/Learning/index.html')
    $validFailures = [System.Collections.Generic.List[string]]::new()
    $null = Test-TargetRequests -Target $target -Har $validHar -SiteTreeUrls $validTree -Failures $validFailures
    if ($validFailures.Count -ne 0) {
        $selfTestFailures.Add("Self-test expected the valid fixture to pass: $($validFailures -join '; ')")
    }

    $fixtures = [ordered]@{
        'an off-origin request' = @([pscustomobject]@{ request = [pscustomobject]@{ method = 'GET'; url = 'https://github.com/AsiBackbone' }; response = [pscustomobject]@{ status = 200 } }), $validTree
        'an off-path request' = @([pscustomobject]@{ request = [pscustomobject]@{ method = 'GET'; url = 'https://asibackbone.github.io/AsiBackbone/' }; response = [pscustomobject]@{ status = 200 } }), $validTree
        'a state-changing method' = @([pscustomobject]@{ request = [pscustomobject]@{ method = 'POST'; url = 'https://asibackbone.github.io/Learning/' }; response = [pscustomobject]@{ status = 405 } }), $validTree
        'a request body' = @([pscustomobject]@{ request = [pscustomobject]@{ method = 'GET'; url = 'https://asibackbone.github.io/Learning/'; postData = [pscustomobject]@{ text = 'q=1' } }; response = [pscustomobject]@{ status = 200 } }), $validTree
        'an unauthorized site-tree node' = $validHar.log.entries, @('https://asibackbone.github.io/Learning/', 'https://doi.org/')
        'an empty request history' = @(), $validTree
    }
    $landing = [pscustomobject]@{
        id = 'landing'
        url = 'https://asibackbone.github.io/'
        excludeRegex = '^(?!https://asibackbone\.github\.io/).*$|^https://asibackbone\.github\.io/(?:Learning|AsiBackbone|NetCoreApplicationTemplate|ReferenceApplication)/.*$'
    }
    $landingHar = [pscustomobject]@{ log = [pscustomobject]@{ entries = @(
        [pscustomobject]@{ request = [pscustomobject]@{ method = 'GET'; url = 'https://asibackbone.github.io/' }; response = [pscustomobject]@{ status = 200 } }
    ) } }
    $landingFailures = [System.Collections.Generic.List[string]]::new()
    $null = Test-TargetRequests -Target $landing -Har $landingHar -SiteTreeUrls @('https://asibackbone.github.io/', 'https://asibackbone.github.io/AsiBackbone') -Failures $landingFailures
    if ($landingFailures.Count -ne 0) {
        $selfTestFailures.Add("Self-test expected the landing fixture to pass: $($landingFailures -join '; ')")
    }
    $excludedRequest = [pscustomobject]@{ log = [pscustomobject]@{ entries = @(
        [pscustomobject]@{ request = [pscustomobject]@{ method = 'GET'; url = 'https://asibackbone.github.io/Learning/index.html' }; response = [pscustomobject]@{ status = 200 } }
    ) } }
    $excludedRequestFailures = [System.Collections.Generic.List[string]]::new()
    $null = Test-TargetRequests -Target $landing -Har $excludedRequest -SiteTreeUrls @('https://asibackbone.github.io/') -Failures $excludedRequestFailures
    if ($excludedRequestFailures.Count -eq 0) {
        $selfTestFailures.Add('Self-test expected a landing request to an excluded documentation path to fail closed.')
    }
    $excludedTreeFailures = [System.Collections.Generic.List[string]]::new()
    $null = Test-TargetRequests -Target $landing -Har $landingHar -SiteTreeUrls @('https://asibackbone.github.io/', 'https://asibackbone.github.io/ReferenceApplication/') -Failures $excludedTreeFailures
    if ($excludedTreeFailures.Count -eq 0) {
        $selfTestFailures.Add('Self-test expected a landing site-tree node on an excluded documentation path to fail closed.')
    }

    $postTreeFailures = [System.Collections.Generic.List[string]]::new()
    $null = Test-TargetRequests -Target $target -Har $validHar -SiteTreeUrls $validTree -SiteTreeMethods @('GET', 'POST') -Failures $postTreeFailures
    if ($postTreeFailures.Count -eq 0) {
        $selfTestFailures.Add('Self-test expected a site-tree POST node to fail closed.')
    }

    $yamlPath = Join-Path ([System.IO.Path]::GetTempPath()) "zap-site-tree-$([guid]::NewGuid()).yaml"
    try {
        @(
            '- node: Sites'
            '  children:'
            '  - node: https://asibackbone.github.io'
            '    children:'
            '    - node: Learning'
            '      url: "https://asibackbone.github.io/Learning/"'
            '      method: GET'
        ) | Set-Content -LiteralPath $yamlPath -Encoding utf8
        $parsedUrls = Read-SiteTreeValues -Path $yamlPath -Key 'url'
        $parsedMethods = Read-SiteTreeValues -Path $yamlPath -Key 'method'
        if ($parsedUrls.Count -ne 1 -or $parsedUrls[0] -cne 'https://asibackbone.github.io/Learning/' -or $parsedMethods.Count -ne 1 -or $parsedMethods[0] -cne 'GET') {
            $selfTestFailures.Add('Self-test expected the site-tree YAML fixture to parse one quoted GET node.')
        }
    }
    finally {
        Remove-Item -LiteralPath $yamlPath -ErrorAction SilentlyContinue
    }
    foreach ($fixture in $fixtures.GetEnumerator()) {
        $fixtureFailures = [System.Collections.Generic.List[string]]::new()
        $har = [pscustomobject]@{ log = [pscustomobject]@{ entries = @($fixture.Value[0]) } }
        $null = Test-TargetRequests -Target $target -Har $har -SiteTreeUrls $fixture.Value[1] -Failures $fixtureFailures
        if ($fixtureFailures.Count -eq 0) {
            $selfTestFailures.Add("Self-test expected $($fixture.Key) to fail closed.")
        }
    }

    if ($selfTestFailures.Count -gt 0) {
        $selfTestFailures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
        exit 1
    }
    Write-Host 'Passive ZAP request validator self-test passed.'
    exit 0
}

$targets = @(Get-Content -Raw -LiteralPath (Join-Path $RepositoryRoot 'zap/targets.json') | ConvertFrom-Json | Select-Object -ExpandProperty targets)
$failures = [System.Collections.Generic.List[string]]::new()
$rows = [System.Collections.Generic.List[string]]::new()
$rows.Add('| Target | Requests | Site-tree nodes | Methods | Boundary |')
$rows.Add('| --- | ---: | ---: | --- | --- |')

foreach ($target in $targets) {
    $targetDirectory = Join-Path $ReportsPath $target.id
    $harPath = Join-Path $targetDirectory 'request-history.har'
    $siteTreePath = Join-Path $targetDirectory 'site-tree.yaml'
    if (-not (Test-Path -LiteralPath $harPath -PathType Leaf) -or -not (Test-Path -LiteralPath $siteTreePath -PathType Leaf)) {
        $failures.Add("$($target.id) did not produce both request-history and site-tree exports.")
        $rows.Add("| $($target.name) | - | - | - | Incomplete |")
        continue
    }

    $targetFailures = [System.Collections.Generic.List[string]]::new()
    $har = Get-Content -Raw -LiteralPath $harPath | ConvertFrom-Json
    $siteTreeUrls = Read-SiteTreeValues -Path $siteTreePath -Key 'url'
    $siteTreeMethods = Read-SiteTreeValues -Path $siteTreePath -Key 'method'
    $inventory = Test-TargetRequests -Target $target -Har $har -SiteTreeUrls $siteTreeUrls -SiteTreeMethods $siteTreeMethods -Failures $targetFailures

    $inventory | ConvertTo-Json -Depth 4 -AsArray | Set-Content -LiteralPath (Join-Path $targetDirectory 'request-inventory.json') -Encoding utf8
    if (-not $KeepHar) {
        # The inventory retains method, URL, and status only; drop captured bodies and headers.
        Remove-Item -LiteralPath $harPath
    }

    $methods = (@($inventory | ForEach-Object { $_.method } | Sort-Object -Unique) -join ', ')
    $boundary = if ($targetFailures.Count -eq 0) { 'Within scope' } else { "Violation ($($targetFailures.Count))" }
    $rows.Add("| $($target.name) | $($inventory.Count) | $(@($siteTreeUrls).Count) | $methods | $boundary |")
    foreach ($failure in $targetFailures) { $failures.Add($failure) }
}

$summary = @(
    ''
    '### Request boundary'
    ''
    'Every recorded request and site-tree node must stay on the exact target origin and path, outside the paths the target excludes, and use GET or HEAD without a body.'
    ''
) + $rows
$summaryPath = Join-Path $ReportsPath 'request-boundary.md'
$summary | Set-Content -LiteralPath $summaryPath -Encoding utf8
if ($env:GITHUB_STEP_SUMMARY) {
    $summary | Add-Content -LiteralPath $env:GITHUB_STEP_SUMMARY -Encoding utf8
}

if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ -ErrorAction Continue }
    exit 1
}

Write-Host "Passive ZAP request boundary passed for $($targets.Count) targets."
