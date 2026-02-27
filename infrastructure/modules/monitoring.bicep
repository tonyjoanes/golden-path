// =============================================================================
// Module: Monitoring (Log Analytics + Application Insights)
// AVM: br/public:avm/res/operational-insights/workspace
//      br/public:avm/res/insights/component
// =============================================================================

@description('Log Analytics workspace name.')
param logAnalyticsName string

@description('Application Insights instance name.')
param appInsightsName string

@description('Azure region.')
param location string

@description('Log retention in days (30-730).')
@minValue(30)
@maxValue(730)
param logRetentionDays int = 30

@description('Application Insights daily data cap in GB. 0 = no cap.')
param dailyCapGb int = 0

@description('Resource tags.')
param tags object = {}

// AVM: Log Analytics Workspace
module logAnalytics 'br/public:avm/res/operational-insights/workspace:0.7.0' = {
  name: '${uniqueString(deployment().name)}-law'
  params: {
    name: logAnalyticsName
    location: location
    skuName: 'PerGB2018'
    dataRetention: logRetentionDays
    tags: tags
  }
}

// AVM: Application Insights (workspace-based, linked to Log Analytics)
module appInsights 'br/public:avm/res/insights/component:0.4.0' = {
  name: '${uniqueString(deployment().name)}-ai'
  params: {
    name: appInsightsName
    location: location
    workspaceResourceId: logAnalytics.outputs.resourceId
    applicationType: 'web'
    kind: 'web'
    dailyQuotaGb: dailyCapGb > 0 ? dailyCapGb : -1
    tags: tags
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('Application Insights connection string (preferred over instrumentation key).')
output appInsightsConnectionString string = appInsights.outputs.connectionString

@description('Application Insights instrumentation key.')
output appInsightsInstrumentationKey string = appInsights.outputs.instrumentationKey

@description('Log Analytics workspace resource ID.')
output workspaceId string = logAnalytics.outputs.resourceId

@description('Log Analytics workspace name.')
output workspaceName string = logAnalytics.outputs.name
