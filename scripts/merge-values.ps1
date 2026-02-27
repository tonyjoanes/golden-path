#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Merges values.yaml with an environment-specific override file and outputs
    a flat parameter hashtable for use in the Bicep deployment.

.DESCRIPTION
    Implements the golden path values merge strategy:
      1. Load values/values.yaml as the base
      2. Deep-merge values/values.<environment>.yaml on top
      3. Optionally deep-merge values/extensions/values.extensions.yaml
      4. Output the merged result as a PowerShell hashtable

    The merge is a DEEP merge: nested objects are recursively merged,
    not replaced wholesale (same behaviour as Helm values merging).

.PARAMETER Environment
    Target environment: dev, staging, or prod.

.PARAMETER ValuesDir
    Path to the values directory. Defaults to <repo-root>/values.

.EXAMPLE
    $params = . ./scripts/merge-values.ps1 -Environment dev
    Write-Host $params.appName
#>

param(
    [Parameter(Mandatory)]
    [ValidateSet('dev', 'staging', 'prod')]
    [string]$Environment,

    [string]$ValuesDir = (Join-Path $PSScriptRoot '../values')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────

function ConvertFrom-YamlSimple {
    <#
    .SYNOPSIS
        Minimal YAML parser — handles the subset used in values files.
        For production use, install the 'powershell-yaml' module instead:
        Install-Module powershell-yaml -Scope CurrentUser
    #>
    param([string]$Path)

    if (-not (Get-Module -ListAvailable -Name 'powershell-yaml')) {
        Write-Warning "Module 'powershell-yaml' not installed. Install it for full YAML support:"
        Write-Warning "  Install-Module powershell-yaml -Scope CurrentUser"
        Write-Warning "Falling back to basic parsing (complex YAML may not parse correctly)."
    }

    # Use powershell-yaml if available
    if (Get-Module -ListAvailable -Name 'powershell-yaml') {
        Import-Module powershell-yaml -ErrorAction SilentlyContinue
        return ConvertFrom-Yaml (Get-Content $Path -Raw)
    }

    # Minimal fallback — handles simple key: value pairs
    $result = [ordered]@{}
    $content = Get-Content $Path
    foreach ($line in $content) {
        if ($line -match '^\s*#' -or [string]::IsNullOrWhiteSpace($line)) { continue }
        if ($line -match '^(\s*)(\w[\w.-]*):\s*(.*)$') {
            $key = $Matches[2]
            $value = $Matches[3].Trim()
            if ($value -and $value -notmatch '^[{[]') {
                $result[$key] = $value
            }
        }
    }
    return $result
}

function Merge-Hashtables {
    <#
    .SYNOPSIS
        Deep-merges $Override on top of $Base. Returns a new hashtable.
    #>
    param(
        [hashtable]$Base,
        [hashtable]$Override
    )

    $result = [ordered]@{}

    # Copy base
    foreach ($key in $Base.Keys) {
        $result[$key] = $Base[$key]
    }

    # Merge override
    foreach ($key in $Override.Keys) {
        if ($result.ContainsKey($key) -and
            $result[$key] -is [hashtable] -and
            $Override[$key] -is [hashtable]) {
            # Recurse for nested objects
            $result[$key] = Merge-Hashtables -Base $result[$key] -Override $Override[$key]
        } else {
            $result[$key] = $Override[$key]
        }
    }

    return $result
}

function Get-FlatParams {
    <#
    .SYNOPSIS
        Flattens the merged values into Bicep deployment parameters.
    #>
    param([hashtable]$Values)

    $env = $Values.global.environment ?? 'dev'

    $params = @{
        appName              = $Values.global.appName
        environment          = $env
        location             = $Values.global.location
        tags                 = $Values.global.tags ?? @{}

        serviceBusSku        = $Values.serviceBus.sku ?? 'Standard'
        serviceBusQueues     = $Values.serviceBus.queues ?? @()

        functionAppHostingPlan = $Values.functionApp.hostingPlan ?? 'consumption'
        dotnetVersion          = $Values.functionApp.dotnetVersion ?? 'v8.0'
        functionAppSettings    = $Values.functionApp.appSettings ?? @()

        appConfigEnabled       = [bool]($Values.appConfiguration.enabled ?? $true)
        appConfigSku           = $Values.appConfiguration.sku ?? 'Standard'
        appConfigSoftDeleteRetentionDays = [int]($Values.appConfiguration.softDeleteRetentionInDays ?? 7)

        logRetentionDays       = [int]($Values.monitoring.logRetentionDays ?? 30)
        appInsightsDailyCapGb  = [int]($Values.monitoring.dailyCapGb ?? 0)

        extensionsEnabled      = [bool]($Values.extensions.enabled ?? $false)
    }

    return $params
}

# ─────────────────────────────────────────────────────────────────────────────
# Main
# ─────────────────────────────────────────────────────────────────────────────

$baseFile = Join-Path $ValuesDir 'values.yaml'
$envFile  = Join-Path $ValuesDir "values.$Environment.yaml"
$extFile  = Join-Path $ValuesDir 'extensions/values.extensions.yaml'

if (-not (Test-Path $baseFile)) {
    throw "Base values file not found: $baseFile"
}

Write-Host "Loading base values: $baseFile"
$base = ConvertFrom-YamlSimple -Path $baseFile

if (Test-Path $envFile) {
    Write-Host "Merging environment overrides: $envFile"
    $envOverrides = ConvertFrom-YamlSimple -Path $envFile
    $merged = Merge-Hashtables -Base $base -Override $envOverrides
} else {
    Write-Warning "No environment overrides found at $envFile — using base values only."
    $merged = $base
}

# Inject the environment name from the parameter (not from the file)
if (-not $merged.ContainsKey('global')) { $merged.global = @{} }
$merged.global.environment = $Environment

# Merge extension values if present
if (Test-Path $extFile) {
    Write-Host "Merging extension values: $extFile"
    $extOverrides = ConvertFrom-YamlSimple -Path $extFile
    $merged = Merge-Hashtables -Base $merged -Override $extOverrides
}

$params = Get-FlatParams -Values $merged

Write-Host "Merged parameters:"
$params | ConvertTo-Json -Depth 10

# Return the params hashtable for use in deploy.ps1
return $params
