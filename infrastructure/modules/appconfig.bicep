// =============================================================================
// Module: Azure App Configuration
// AVM: br/public:avm/res/app-configuration/configuration-store
// =============================================================================
//
// Centralised configuration store with two integration modes:
//
// MODE 1 — App Config provider in Program.cs (runtime, after startup)
//   The function app loads values from App Config via IConfiguration after
//   the host is built. Good for: application settings, feature flags,
//   downstream service URLs, timeouts. These are NOT available as env vars.
//
// MODE 2 — App Configuration references in Function App settings (IaC-set)
//   The App Service platform resolves @Microsoft.AppConfiguration(...) values
//   in Function App settings BEFORE the process starts. The resolved value
//   arrives as a normal environment variable — indistinguishable from a
//   hardcoded app setting. This means trigger bindings CAN read them.
//
//   This is how the golden path handles ServiceBus__QueueName:
//     IaC writes the queue name to App Config (this module, keyValues param)
//     IaC sets the Function App setting to an @Microsoft.AppConfiguration ref
//     Platform resolves → env var → Functions host binds the trigger
//
//   Squads can change the queue name in App Config without redeploying IaC.
//   The function will pick it up on next restart.
//
//   Requires: keyVaultReferenceIdentity set on the Function App (see
//   functionapp.bicep) and App Configuration Data Reader role on the identity.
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

// =============================================================================
// Key-values written to App Config by IaC (MODE 2 — App Config references)
// =============================================================================
//
// Bicep writes these values into App Config at deploy time. The Function App
// then references them via @Microsoft.AppConfiguration(...) in its app settings
// so they are resolved by the platform before the process starts.
//
// This is the golden path's primary mechanism for trigger-required settings
// that squads may want to change without redeploying infrastructure.
//
// Schema for each item:
//   key   (required) — App Config key, e.g. "ServiceBus:QueueName"
//   value (required) — The setting value
//   label (optional) — Label for the key-value, e.g. environment name.
//                      Use labels to keep dev/staging/prod values separate
//                      in a shared App Config store.
//
@description('Key-value pairs to write into the App Configuration store.')
param keyValues array = []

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

// =============================================================================
// Write key-values to the store
// =============================================================================
//
// We reference the existing store resource (created by the AVM module above)
// as the parent for the key-value child resources.
//
// Key-value resource name format: '{key}' or '{key}${label}'
// The $ character separates the key from the label in the ARM resource name.
// ARM handles URL-encoding of special characters (e.g. ':' → '%3A') internally
// when using the parent property — you can use the raw key name here.
//
resource existingConfigStore 'Microsoft.AppConfiguration/configurationStores@2023-03-01' existing = {
  name: configStoreName
}

resource configKeyValue 'Microsoft.AppConfiguration/configurationStores/keyValues@2023-03-01' = [for kv in keyValues: {
  parent: existingConfigStore
  // If a label is provided append it after '$' — this scopes the value to
  // a specific environment in a shared App Config store.
  name: '${kv.key}${kv.?label != null ? \'$${kv.label}\' : \'\'}'
  properties: {
    value: kv.value
  }
  dependsOn: [configStore]
}]

// ============================================================================
// Outputs
// ============================================================================

@description('App Configuration store endpoint URL.')
output endpoint string = configStore.outputs.endpoint

@description('App Configuration store resource ID.')
output configStoreId string = configStore.outputs.resourceId

@description('App Configuration store name.')
output configStoreName string = configStore.outputs.name
