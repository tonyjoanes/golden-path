// =============================================================================
// Module: Storage Account
// AVM: br/public:avm/res/storage/storage-account
// =============================================================================
//
// Storage account required by the Azure Functions runtime for:
//   - Blob storage: function code packages, host state
//   - Queue storage: internal trigger state
//   - Table storage: distributed lock management
//
// Access is granted via role assignment to the managed identity (no keys).
//
// =============================================================================

@description('Storage account name. Max 24 chars, lowercase alphanumeric.')
@maxLength(24)
param storageAccountName string

@description('Azure region.')
param location string

@description('Principal ID of the managed identity to grant Storage access.')
param managedIdentityPrincipalId string

@description('Resource tags.')
param tags object = {}

// Built-in role definition IDs for storage
var storageBlobDataOwnerRoleId = 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'
var storageQueueDataContributorRoleId = '974c5e8b-45b9-4653-ba55-5f855dd0fb88'
var storageTableDataContributorRoleId = '0a9a7e1f-b9d0-4cc4-a60d-0319b160aaa3'

// AVM: Storage Account
module storageAccount 'br/public:avm/res/storage/storage-account:0.14.0' = {
  name: '${uniqueString(deployment().name)}-st'
  params: {
    name: storageAccountName
    location: location
    skuName: 'Standard_LRS'
    kind: 'StorageV2'
    accessTier: 'Hot'
    // Disable public blob access
    allowBlobPublicAccess: false
    // Require HTTPS
    supportsHttpsTrafficOnly: true
    // Minimum TLS version
    minimumTlsVersion: 'TLS1_2'
    // Role assignments for managed identity (passwordless access)
    roleAssignments: [
      {
        principalId: managedIdentityPrincipalId
        roleDefinitionIdOrName: storageBlobDataOwnerRoleId
        principalType: 'ServicePrincipal'
      }
      {
        principalId: managedIdentityPrincipalId
        roleDefinitionIdOrName: storageQueueDataContributorRoleId
        principalType: 'ServicePrincipal'
      }
      {
        principalId: managedIdentityPrincipalId
        roleDefinitionIdOrName: storageTableDataContributorRoleId
        principalType: 'ServicePrincipal'
      }
    ]
    tags: tags
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('Storage account name.')
output storageAccountName string = storageAccount.outputs.name

@description('Storage account resource ID.')
output storageAccountId string = storageAccount.outputs.resourceId

@description('Storage account primary blob endpoint.')
output blobEndpoint string = storageAccount.outputs.primaryBlobEndpoint
