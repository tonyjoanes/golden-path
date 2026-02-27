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

@description('Deployment environment. Used as the label in App Configuration references so dev/staging/prod values are scoped correctly in a shared store.')
param environment string = ''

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
// App settings — three categories with different resolution mechanisms
//
// CATEGORY 1 — DIRECT ENV VARS (always hardcoded app settings)
// ─────────────────────────────────────────────────────────────────────────
// These MUST be direct app settings because they are needed to access
// App Configuration in the first place, or are fundamental runtime settings
// that cannot vary per environment without an IaC change anyway.
// Examples: namespace FQDNs, credential type, storage account name,
//           AppConfigurationEndpoint itself (circular if in App Config).
//
// CATEGORY 2 — APP CONFIG REFERENCES (resolved by App Service platform)
// ─────────────────────────────────────────────────────────────────────────
// App settings whose VALUE is @Microsoft.AppConfiguration(Endpoint=...;Key=...)
// The App Service platform resolves these BEFORE the process starts by calling
// App Configuration using keyVaultReferenceIdentity (set below on the site).
// The trigger sees a normal environment variable — no code change required.
// This is how settings that COULD change without IaC are handled:
//   - IaC writes the initial value to App Config (appconfig.bicep keyValues)
//   - The Function App setting holds a reference, not the value
//   - A squad can update the App Config value via CLI/portal without redeployment
//
// CATEGORY 3 — RUNTIME SETTINGS (loaded by Program.cs via App Config provider)
// ─────────────────────────────────────────────────────────────────────────
// Squad-specific settings (feature flags, downstream URLs, timeouts) stored
// directly in App Configuration and read via IConfiguration after startup.
// NOT available to trigger bindings. Do not put them here — put them in
// App Configuration and reference via IConfiguration["MySection:MySetting"].
// ============================================================================

// ── CATEGORY 2: ServiceBus__QueueName via App Config reference ────────────
//
// The queue name is written into App Config by IaC (see main.bicep →
// appconfig.bicep keyValues). When App Config is enabled the app setting value
// is an @Microsoft.AppConfiguration reference — the platform resolves it to
// the actual queue name before the process starts, so %ServiceBus__QueueName%
// in the [ServiceBusTrigger] attribute resolves correctly.
//
// This lets a squad change which queue the function listens on by updating the
// App Config value (e.g. during a blue/green queue migration) without touching
// IaC. When App Config is disabled we fall back to the direct value.
var serviceBusQueueNameSetting = !empty(appConfigEndpoint) ? {
  name: 'ServiceBus__QueueName'
  // Label scopes the lookup to this environment in a shared App Config store.
  value: '@Microsoft.AppConfiguration(Endpoint=${appConfigEndpoint}; Key=ServiceBus:QueueName; Label=${environment})'
} : {
  name: 'ServiceBus__QueueName'
  value: serviceBusTriggerQueue
}

var coreAppSettings = [
  // ── CATEGORY 1: Runtime bootstrap ─────────────────────────────────────────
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
  // ── CATEGORY 1: Storage — must be direct (bootstraps the Functions runtime)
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
  // ── CATEGORY 1: Service Bus connection — must be direct
  // The namespace FQDN and auth method are infrastructure concerns that only
  // change when the Service Bus namespace itself changes — i.e. an IaC event.
  // There is no benefit to reading these from App Config.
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
  // ── CATEGORY 2: Queue name — App Config reference (or direct fallback)
  // See serviceBusQueueNameSetting variable above for full explanation.
  serviceBusQueueNameSetting
  // ── CATEGORY 1: Observability bootstrap
  {
    name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
    value: appInsightsConnectionString
  }
  // ── CATEGORY 1: Identity — must be direct (used to ACCESS App Config)
  {
    name: 'AZURE_CLIENT_ID'
    value: managedIdentityClientId
  }
]

// AppConfigurationEndpoint is CATEGORY 1 — it cannot be stored in App Config
// (circular) and is needed before App Config is accessible.
var appConfigSettings = !empty(appConfigEndpoint) ? [
  {
    name: 'AppConfigurationEndpoint'
    value: appConfigEndpoint
  }
] : []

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
    // ── keyVaultReferenceIdentity ─────────────────────────────────────────
    // Despite the name, this property controls which managed identity the
    // App Service PLATFORM uses to resolve BOTH @Microsoft.KeyVault and
    // @Microsoft.AppConfiguration references in app settings.
    //
    // Without this, App Config references remain as literal strings and
    // trigger bindings that depend on them will fail to resolve.
    //
    // Only set when App Config is in use — has no effect otherwise.
    keyVaultReferenceIdentity: !empty(appConfigEndpoint) ? managedIdentityId : null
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
