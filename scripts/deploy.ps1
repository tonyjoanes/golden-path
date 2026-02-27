#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Golden Path deployment script — deploys infrastructure and optionally the
    function app for a given environment.

.DESCRIPTION
    Orchestrates the full deployment:
      1. Merges values files for the target environment
      2. Ensures the resource group exists
      3. Deploys core infrastructure (Bicep + AVM)
      4. Optionally deploys squad extensions (if extensions.enabled = true)
      5. Optionally builds and deploys the function app code

.PARAMETER Environment
    Target environment: dev, staging, or prod.

.PARAMETER ResourceGroupName
    Name of the Azure resource group to deploy into.

.PARAMETER SubscriptionId
    Azure subscription ID. Uses current az login subscription if not specified.

.PARAMETER DeployApp
    Also build and deploy the function app code after infrastructure.

.PARAMETER DeployInfra
    Deploy infrastructure. Default: true.

.PARAMETER WhatIf
    Perform a what-if deployment (preview changes without deploying).

.EXAMPLE
    # Preview infrastructure changes for dev
    ./scripts/deploy.ps1 -Environment dev -ResourceGroupName rg-myapp-dev -WhatIf

.EXAMPLE
    # Full deploy to dev (infra + app)
    ./scripts/deploy.ps1 -Environment dev -ResourceGroupName rg-myapp-dev -DeployApp

.EXAMPLE
    # Infrastructure only for prod
    ./scripts/deploy.ps1 -Environment prod -ResourceGroupName rg-myapp-prod
#>

param(
    [Parameter(Mandatory)]
    [ValidateSet('dev', 'staging', 'prod')]
    [string]$Environment,

    [Parameter(Mandatory)]
    [string]$ResourceGroupName,

    [string]$SubscriptionId,

    [switch]$DeployApp,

    [bool]$DeployInfra = $true,

    [switch]$WhatIf
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot        = Resolve-Path (Join-Path $PSScriptRoot '..')
$InfraDir        = Join-Path $RepoRoot 'infrastructure'
$FunctionAppDir  = Join-Path $RepoRoot 'function-app'
$ScriptsDir      = Join-Path $RepoRoot 'scripts'

# ─────────────────────────────────────────────────────────────────────────────
# Helpers
# ─────────────────────────────────────────────────────────────────────────────

function Write-Step([string]$Message) {
    Write-Host "`n── $Message" -ForegroundColor Cyan
}

function Assert-AzCli {
    if (-not (Get-Command az -ErrorAction SilentlyContinue)) {
        throw "Azure CLI not found. Install from: https://docs.microsoft.com/cli/azure/install-azure-cli"
    }
    $account = az account show 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Not logged in to Azure. Run 'az login' first."
    }
    Write-Host "Logged in as: $((az account show --query user.name -o tsv))" -ForegroundColor Green
}

function Assert-DotNet {
    if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
        throw ".NET SDK not found. Install from: https://dot.net"
    }
}

# ─────────────────────────────────────────────────────────────────────────────
# 1. Validate prerequisites
# ─────────────────────────────────────────────────────────────────────────────

Write-Step "Validating prerequisites"
Assert-AzCli

if ($SubscriptionId) {
    Write-Host "Setting subscription: $SubscriptionId"
    az account set --subscription $SubscriptionId
    if ($LASTEXITCODE -ne 0) { throw "Failed to set subscription." }
}

# ─────────────────────────────────────────────────────────────────────────────
# 2. Merge values
# ─────────────────────────────────────────────────────────────────────────────

Write-Step "Merging values for environment: $Environment"
$params = & "$ScriptsDir/merge-values.ps1" -Environment $Environment

# ─────────────────────────────────────────────────────────────────────────────
# 3. Ensure resource group exists
# ─────────────────────────────────────────────────────────────────────────────

Write-Step "Ensuring resource group: $ResourceGroupName"
$rgExists = az group exists --name $ResourceGroupName
if ($rgExists -eq 'false') {
    Write-Host "Creating resource group $ResourceGroupName in $($params.location)"
    az group create `
        --name $ResourceGroupName `
        --location $params.location `
        --tags environment=$Environment managedBy=golden-path
    if ($LASTEXITCODE -ne 0) { throw "Failed to create resource group." }
} else {
    Write-Host "Resource group $ResourceGroupName already exists."
}

# ─────────────────────────────────────────────────────────────────────────────
# 4. Build Bicep parameter arguments
# ─────────────────────────────────────────────────────────────────────────────

# Convert hashtable params to az CLI --parameters format
$bicepParams = @(
    "appName=$($params.appName)"
    "environment=$($params.environment)"
    "location=$($params.location)"
    "serviceBusSku=$($params.serviceBusSku)"
    "functionAppHostingPlan=$($params.functionAppHostingPlan)"
    "dotnetVersion=$($params.dotnetVersion)"
    "appConfigEnabled=$($params.appConfigEnabled.ToString().ToLower())"
    "appConfigSku=$($params.appConfigSku)"
    "logRetentionDays=$($params.logRetentionDays)"
    "appInsightsDailyCapGb=$($params.appInsightsDailyCapGb)"
    "extensionsEnabled=$($params.extensionsEnabled.ToString().ToLower())"
)

# Serialise arrays as JSON for az CLI
if ($params.serviceBusQueues -and $params.serviceBusQueues.Count -gt 0) {
    $queuesJson = $params.serviceBusQueues | ConvertTo-Json -Compress -Depth 5
    $bicepParams += "serviceBusQueues=$queuesJson"
}

if ($params.tags -and $params.tags.Count -gt 0) {
    $tagsJson = $params.tags | ConvertTo-Json -Compress
    $bicepParams += "tags=$tagsJson"
}

# ─────────────────────────────────────────────────────────────────────────────
# 5. Deploy infrastructure
# ─────────────────────────────────────────────────────────────────────────────

if ($DeployInfra) {
    Write-Step "Deploying infrastructure ($( $WhatIf ? 'WHAT-IF' : 'LIVE'))"

    $deploymentName = "golden-path-$Environment-$(Get-Date -Format 'yyyyMMdd-HHmmss')"

    if ($WhatIf) {
        az deployment group what-if `
            --resource-group $ResourceGroupName `
            --template-file "$InfraDir/main.bicep" `
            --parameters @bicepParams `
            --name $deploymentName
    } else {
        $output = az deployment group create `
            --resource-group $ResourceGroupName `
            --template-file "$InfraDir/main.bicep" `
            --parameters @bicepParams `
            --name $deploymentName `
            --output json | ConvertFrom-Json

        if ($LASTEXITCODE -ne 0) { throw "Infrastructure deployment failed." }

        Write-Host "Infrastructure deployed successfully." -ForegroundColor Green

        # Extract outputs for use in app deployment
        $infraOutputs = $output.properties.outputs
        $functionAppName = $infraOutputs.functionAppName.value
    }
}

# ─────────────────────────────────────────────────────────────────────────────
# 6. Deploy squad extensions (if enabled)
# ─────────────────────────────────────────────────────────────────────────────

$extensionBicep = Join-Path $InfraDir 'squad-extensions/extension.bicep'
if ($params.extensionsEnabled -and (Test-Path $extensionBicep) -and -not $WhatIf) {
    Write-Step "Deploying squad extensions"

    $extDeploymentName = "golden-path-extensions-$Environment-$(Get-Date -Format 'yyyyMMdd-HHmmss')"

    az deployment group create `
        --resource-group $ResourceGroupName `
        --template-file $extensionBicep `
        --parameters `
            appName=$($params.appName) `
            environment=$($params.environment) `
            location=$($params.location) `
            managedIdentityId=$($infraOutputs.managedIdentityId.value) `
            managedIdentityPrincipalId=$($infraOutputs.functionAppPrincipalId.value) `
            logAnalyticsWorkspaceId=$($infraOutputs.logAnalyticsWorkspaceId.value) `
        --name $extDeploymentName `
        --output none

    if ($LASTEXITCODE -ne 0) { throw "Extension deployment failed." }
    Write-Host "Squad extensions deployed successfully." -ForegroundColor Green
}

# ─────────────────────────────────────────────────────────────────────────────
# 7. Build and deploy the function app
# ─────────────────────────────────────────────────────────────────────────────

if ($DeployApp -and -not $WhatIf) {
    Write-Step "Building function app"
    Assert-DotNet

    $publishDir = Join-Path $env:TEMP "golden-path-publish-$(Get-Date -Format 'yyyyMMddHHmmss')"
    dotnet publish "$FunctionAppDir/src/GoldenPath.FunctionApp" `
        --configuration Release `
        --output $publishDir `
        --runtime linux-x64 `
        --self-contained false

    if ($LASTEXITCODE -ne 0) { throw "Function app build failed." }

    Write-Step "Packaging function app"
    $zipPath = "$publishDir.zip"
    Compress-Archive -Path "$publishDir/*" -DestinationPath $zipPath -Force

    Write-Step "Deploying function app: $functionAppName"
    az functionapp deployment source config-zip `
        --resource-group $ResourceGroupName `
        --name $functionAppName `
        --src $zipPath

    if ($LASTEXITCODE -ne 0) { throw "Function app deployment failed." }

    Write-Host "Function app deployed successfully." -ForegroundColor Green

    # Clean up
    Remove-Item $publishDir -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $zipPath -Force -ErrorAction SilentlyContinue
}

Write-Host "`nDeployment complete." -ForegroundColor Green
