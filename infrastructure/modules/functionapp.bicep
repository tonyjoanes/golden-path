// =============================================================================
// Module: Function App + App Service Plan
// AVM: br/public:avm/res/web/serverfarm
//      br/public:avm/res/web/site
// =============================================================================
//
// Deploys an Azure Function App (isolated .NET worker) with:
//   - User-assigned managed identity (no connection strings)
//   - Service Bus trigger via FQDN + managed identity
//   - App Configuration endpoint for centralised config
//   - Application Insights for observability
//
// =============================================================================

@description('Function App name.')
param functionAppName string

@description('App Service Plan name.')
param appServicePlanName string

@description('Azure region.')
param location string

@description('Hosting plan type: consumption (serverless) or premium.')
@allowed(['consumption', 'premium'])
param hostingPlan string = 'consumption'

@description('.NET version for the isolated worker.')
param dotnetVersion string = 'v8.0'

@description('Resource ID of the user-assigned managed identity.')
param managedIdentityId string

@description('Client ID of the user-assigned managed identity.')
param managedIdentityClientId string

@description('Storage account name (used by Functions runtime).')
param storageAccountName string

@description('Application Insights connection string.')
param appInsightsConnectionString string

@description('Service Bus namespace FQDN (e.g. myns.servicebus.windows.net).')
param serviceBusNamespaceFqdn string

@description('Name of the Service Bus queue to trigger on.')
param serviceBusTriggerQueue string

@description('App Configuration endpoint URL. Empty string disables App Config.')
param appConfigEndpoint string = ''

@description('Additional app settings from values.yaml.')
param additionalAppSettings array = []

@description('Resource tags.')
param tags object = {}

// ============================================================================
// App Service Plan SKU selection based on hosting plan
// ============================================================================

var planSku = hostingPlan == 'premium' ? {
  name: 'EP1'        // Elastic Premium 1 - 1 vCPU, 3.5 GB RAM
  tier: 'ElasticPremium'
  size: 'EP1'
  family: 'EP'
  capacity: 1
} : {
  name: 'Y1'         // Consumption (dynamic)
  tier: 'Dynamic'
  size: 'Y1'
  family: 'Y'
  capacity: 0
}

var planKind = 'functionapp'

// ============================================================================
// Core app settings — wired automatically from other modules
// ============================================================================

var coreAppSettings = [
  // ── Runtime ──────────────────────────────────────────────────────────────
  {
    name: 'FUNCTIONS_EXTENSION_VERSION'
    value: '~4'
  }
  {
    name: 'FUNCTIONS_WORKER_RUNTIME'
    value: 'dotnet-isolated'
  }
  {
    name: 'WEBSITE_USE_PLACEHOLDER_DOTNETISOLATED'
    value: '1'
  }
  // ── Storage (managed identity — no keys) ─────────────────────────────────
  {
    name: 'AzureWebJobsStorage__accountName'
    value: storageAccountName
  }
  {
    name: 'AzureWebJobsStorage__credential'
    value: 'managedidentity'
  }
  {
    name: 'AzureWebJobsStorage__clientId'
    value: managedIdentityClientId
  }
  // ── Service Bus trigger (managed identity — no connection strings) ────────
  {
    name: 'ServiceBus__fullyQualifiedNamespace'
    value: serviceBusNamespaceFqdn
  }
  {
    name: 'ServiceBus__credential'
    value: 'managedidentity'
  }
  {
    name: 'ServiceBus__clientId'
    value: managedIdentityClientId
  }
  {
    name: 'ServiceBus__QueueName'
    value: serviceBusTriggerQueue
  }
  // ── Observability ─────────────────────────────────────────────────────────
  {
    name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
    value: appInsightsConnectionString
  }
  // ── Managed Identity client ID (used by DefaultAzureCredential) ───────────
  {
    name: 'AZURE_CLIENT_ID'
    value: managedIdentityClientId
  }
]

// App Configuration setting (only when endpoint is provided)
var appConfigSettings = !empty(appConfigEndpoint) ? [
  {
    name: 'AppConfigurationEndpoint'
    value: appConfigEndpoint
  }
] : []

// Merge all app settings
var allAppSettings = concat(coreAppSettings, appConfigSettings, additionalAppSettings)

// ============================================================================
// AVM: App Service Plan
// ============================================================================

module appServicePlan 'br/public:avm/res/web/serverfarm:0.3.0' = {
  name: '${uniqueString(deployment().name)}-asp'
  params: {
    name: appServicePlanName
    location: location
    skuName: planSku.name
    skuCapacity: planSku.capacity
    kind: planKind
    tags: tags
  }
}

// ============================================================================
// AVM: Function App
// ============================================================================

module functionAppSite 'br/public:avm/res/web/site:0.11.0' = {
  name: '${uniqueString(deployment().name)}-fa'
  params: {
    name: functionAppName
    location: location
    kind: 'functionapp'
    serverFarmResourceId: appServicePlan.outputs.resourceId
    // Assign the user-managed identity
    managedIdentities: {
      userAssignedResourceIds: [managedIdentityId]
    }
    siteConfig: {
      appSettings: allAppSettings
      netFrameworkVersion: dotnetVersion
      use32BitWorkerProcess: false
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      http20Enabled: true
    }
    httpsOnly: true
    tags: tags
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('Function App name.')
output functionAppName string = functionAppSite.outputs.name

@description('Function App default hostname URL.')
output functionAppUrl string = 'https://${functionAppSite.outputs.defaultHostname}'

@description('Function App resource ID.')
output functionAppId string = functionAppSite.outputs.resourceId
