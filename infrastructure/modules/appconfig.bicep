// =============================================================================
// Module: Azure App Configuration
// AVM: br/public:avm/res/app-configuration/configuration-store
// =============================================================================
//
// Centralised configuration store. The function app reads from this at
// startup via IConfiguration (see Program.cs). The managed identity is
// granted 'App Configuration Data Reader' role.
//
// Squads store non-secret app settings here and reference them via:
//   IConfiguration["MySection:MySetting"]
//
// For secrets, use Key Vault references within App Configuration.
//
// =============================================================================

@description('App Configuration store name.')
param configStoreName string

@description('Azure region.')
param location string

@description('SKU. Free (1 per subscription) or Standard.')
@allowed(['Free', 'Standard'])
param skuName string = 'Standard'

@description('Soft-delete retention in days (1-7).')
@minValue(1)
@maxValue(7)
param softDeleteRetentionInDays int = 7

@description('Principal ID of the managed identity to grant Data Reader role.')
param managedIdentityPrincipalId string

@description('Resource tags.')
param tags object = {}

// AVM: App Configuration Store
module configStore 'br/public:avm/res/app-configuration/configuration-store:0.5.0' = {
  name: '${uniqueString(deployment().name)}-appconfig'
  params: {
    name: configStoreName
    location: location
    sku: skuName
    // Soft delete protects against accidental deletion
    softDeleteRetentionInDays: skuName == 'Standard' ? softDeleteRetentionInDays : 0
    // Disable local auth - managed identity only
    disableLocalAuth: true
    // Grant managed identity read access
    roleAssignments: [
      {
        principalId: managedIdentityPrincipalId
        roleDefinitionIdOrName: 'App Configuration Data Reader'
        principalType: 'ServicePrincipal'
      }
    ]
    tags: tags
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('App Configuration store endpoint URL.')
output endpoint string = configStore.outputs.endpoint

@description('App Configuration store resource ID.')
output configStoreId string = configStore.outputs.resourceId

@description('App Configuration store name.')
output configStoreName string = configStore.outputs.name
