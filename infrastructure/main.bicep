// =============================================================================
// Golden Path - Azure Function App with Service Bus Trigger
// =============================================================================
//
// This is the root orchestrator. It is driven entirely by values passed in
// from your values.yaml files via the deployment pipeline.
//
// Resources deployed:
//   1. User-assigned managed identity (pre-created for predictable RBAC)
//   2. Log Analytics workspace + Application Insights
//   3. Storage account (required by Function App runtime)
//   4. Service Bus namespace + queues
//   5. App Configuration store (optional)
//   6. App Service Plan + Function App
//   7. RBAC role assignments (passwordless auth - no connection strings)
//
// =============================================================================

targetScope = 'resourceGroup'

// ============================================================================
// Parameters — all driven by values files
// ============================================================================

@description('Application name prefix. Used to name all resources.')
@minLength(2)
@maxLength(20)
param appName string

@description('Deployment environment.')
@allowed(['dev', 'staging', 'prod'])
param environment string

@description('Azure region for all resources.')
param location string = resourceGroup().location

@description('Resource tags applied to all resources.')
param tags object = {}

// Service Bus
@description('Service Bus namespace SKU.')
@allowed(['Basic', 'Standard', 'Premium'])
param serviceBusSku string = 'Standard'

@description('Service Bus queues to create. First queue is used as the function trigger.')
param serviceBusQueues array = [
  {
    name: 'incoming-messages'
    maxSizeInMegabytes: 1024
    maxDeliveryCount: 10
    lockDuration: 'PT1M'
    defaultMessageTimeToLive: 'P14D'
    deadLetteringOnMessageExpiration: true
  }
]

// Function App
@description('Function App hosting plan type.')
@allowed(['consumption', 'premium'])
param functionAppHostingPlan string = 'consumption'

@description('.NET version for the function app.')
param dotnetVersion string = 'v8.0'

@description('Additional app settings for the function app.')
param functionAppSettings array = []

// App Configuration
@description('Enable Azure App Configuration.')
param appConfigEnabled bool = true

@description('App Configuration SKU.')
@allowed(['Free', 'Standard'])
param appConfigSku string = 'Standard'

@description('App Configuration soft-delete retention in days.')
param appConfigSoftDeleteRetentionDays int = 7

// Monitoring
@description('Log Analytics workspace retention in days.')
param logRetentionDays int = 30

@description('Application Insights daily data cap in GB. 0 = unlimited.')
param appInsightsDailyCapGb int = 0

// Extensions
@description('Enable squad extensions deployment.')
param extensionsEnabled bool = false

// ============================================================================
// Variables — resource naming convention
// ============================================================================

var resourcePrefix = '${appName}-${environment}'
var identityName = '${resourcePrefix}-id'
var logAnalyticsName = '${resourcePrefix}-law'
var appInsightsName = '${resourcePrefix}-ai'
// Storage name: no hyphens, max 24 chars, lowercase
var storageAccountName = take(toLower(replace('${appName}${environment}st', '-', '')), 24)
var serviceBusNamespaceName = '${resourcePrefix}-sb'
var appServicePlanName = '${resourcePrefix}-asp'
var functionAppName = '${resourcePrefix}-fa'
var appConfigName = '${resourcePrefix}-appconfig'

var commonTags = union(tags, {
  environment: environment
  appName: appName
  managedBy: 'golden-path'
  deployedAt: utcNow('yyyy-MM-dd')
})

// ============================================================================
// 1. User-assigned Managed Identity
//    Created first so we can assign RBAC roles before deploying the function.
// ============================================================================

module identity 'modules/identity.bicep' = {
  name: '${resourcePrefix}-identity'
  params: {
    identityName: identityName
    location: location
    tags: commonTags
  }
}

// ============================================================================
// 2. Monitoring — Log Analytics + App Insights
// ============================================================================

module monitoring 'modules/monitoring.bicep' = {
  name: '${resourcePrefix}-monitoring'
  params: {
    logAnalyticsName: logAnalyticsName
    appInsightsName: appInsightsName
    location: location
    logRetentionDays: logRetentionDays
    dailyCapGb: appInsightsDailyCapGb
    tags: commonTags
  }
}

// ============================================================================
// 3. Storage Account — required by the Function App runtime
// ============================================================================

module storage 'modules/storage.bicep' = {
  name: '${resourcePrefix}-storage'
  params: {
    storageAccountName: storageAccountName
    location: location
    managedIdentityPrincipalId: identity.outputs.principalId
    tags: commonTags
  }
}

// ============================================================================
// 4. Service Bus Namespace + Queues
//    Role: Azure Service Bus Data Receiver assigned to managed identity
// ============================================================================

module serviceBus 'modules/servicebus.bicep' = {
  name: '${resourcePrefix}-servicebus'
  params: {
    namespaceName: serviceBusNamespaceName
    location: location
    skuName: serviceBusSku
    queues: serviceBusQueues
    managedIdentityPrincipalId: identity.outputs.principalId
    tags: commonTags
  }
}

// ============================================================================
// 5. App Configuration (optional)
//    Role: App Configuration Data Reader assigned to managed identity
//
//    Key-values written here become available as App Configuration references
//    in the Function App settings. The App Service platform resolves
//    @Microsoft.AppConfiguration(...) references before the process starts,
//    so they arrive as normal environment variables — safe for trigger bindings.
//
//    Squads can update these values in App Config (portal/CLI) without
//    redeploying IaC. The function picks up changes on next restart.
// ============================================================================

var triggerQueueName = length(serviceBusQueues) > 0 ? serviceBusQueues[0].name : 'incoming-messages'

module appConfig 'modules/appconfig.bicep' = if (appConfigEnabled) {
  name: '${resourcePrefix}-appconfig'
  params: {
    configStoreName: appConfigName
    location: location
    skuName: appConfigSku
    softDeleteRetentionInDays: appConfigSoftDeleteRetentionDays
    managedIdentityPrincipalId: identity.outputs.principalId
    tags: commonTags
    // Seed App Config with the trigger queue name.
    // The Function App setting references this via @Microsoft.AppConfiguration
    // so the platform resolves it before the process starts (see functionapp.bicep).
    // Label = environment so dev/staging/prod are isolated in a shared store.
    keyValues: [
      {
        key: 'ServiceBus:QueueName'
        value: triggerQueueName
        label: environment
      }
      // Add more key-values here for any trigger-bound setting that squads
      // may need to change between deployments without running IaC.
    ]
  }
}

// ============================================================================
// 6. Function App + App Service Plan
// ============================================================================

module functionApp 'modules/functionapp.bicep' = {
  name: '${resourcePrefix}-functionapp'
  params: {
    functionAppName: functionAppName
    appServicePlanName: appServicePlanName
    location: location
    hostingPlan: functionAppHostingPlan
    dotnetVersion: dotnetVersion
    environment: environment
    managedIdentityId: identity.outputs.identityId
    managedIdentityClientId: identity.outputs.clientId
    storageAccountName: storage.outputs.storageAccountName
    appInsightsConnectionString: monitoring.outputs.appInsightsConnectionString
    serviceBusNamespaceFqdn: serviceBus.outputs.namespaceFqdn
    serviceBusTriggerQueue: triggerQueueName
    appConfigEndpoint: appConfigEnabled ? appConfig.outputs.endpoint : ''
    additionalAppSettings: functionAppSettings
    tags: commonTags
  }
}

// ============================================================================
// Outputs — used by CI/CD pipeline and squad extensions
// ============================================================================

output functionAppName string = functionApp.outputs.functionAppName
output functionAppUrl string = functionApp.outputs.functionAppUrl
output functionAppPrincipalId string = identity.outputs.principalId
output serviceBusNamespaceName string = serviceBus.outputs.namespaceName
output serviceBusNamespaceFqdn string = serviceBus.outputs.namespaceFqdn
output appConfigEndpoint string = appConfigEnabled ? appConfig.outputs.endpoint : ''
output appInsightsConnectionString string = monitoring.outputs.appInsightsConnectionString
output logAnalyticsWorkspaceId string = monitoring.outputs.workspaceId
output managedIdentityId string = identity.outputs.identityId
output extensionsEnabled bool = extensionsEnabled
