// =============================================================================
// Module: User-Assigned Managed Identity
// AVM: br/public:avm/res/managed-identity/user-assigned-identity
// =============================================================================
//
// Creates a user-assigned managed identity used by the function app.
// Using user-assigned (vs system-assigned) means we can pre-assign RBAC
// roles before the function app is deployed, avoiding race conditions.
//
// =============================================================================

@description('Name of the user-assigned managed identity.')
param identityName string

@description('Azure region.')
param location string

@description('Resource tags.')
param tags object = {}

// AVM: User-Assigned Managed Identity
module managedIdentity 'br/public:avm/res/managed-identity/user-assigned-identity:0.4.0' = {
  name: '${uniqueString(deployment().name)}-id'
  params: {
    name: identityName
    location: location
    tags: tags
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('Resource ID of the managed identity.')
output identityId string = managedIdentity.outputs.resourceId

@description('Principal ID (object ID) - used for RBAC assignments.')
output principalId string = managedIdentity.outputs.principalId

@description('Client ID - used in app settings for DefaultAzureCredential.')
output clientId string = managedIdentity.outputs.clientId

@description('Tenant ID.')
output tenantId string = managedIdentity.outputs.tenantId
