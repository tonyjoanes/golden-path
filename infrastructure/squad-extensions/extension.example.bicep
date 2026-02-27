// =============================================================================
// Squad Extension Example — Cosmos DB
// =============================================================================
//
// This is an example extension that adds Cosmos DB to the golden path.
// Copy this to extension.bicep and customise for your needs.
//
// All parameters are provided automatically by the deployment pipeline
// from the golden path main.bicep outputs.
//
// =============================================================================

targetScope = 'resourceGroup'

// ============================================================================
// Parameters — injected from golden path outputs
// ============================================================================

@description('Application name prefix.')
param appName string

@description('Deployment environment.')
param environment string

@description('Azure region.')
param location string

@description('Common tags.')
param tags object = {}

@description('Resource ID of the user-assigned managed identity.')
param managedIdentityId string

@description('Principal ID of the managed identity for RBAC assignments.')
param managedIdentityPrincipalId string

@description('Log Analytics workspace resource ID.')
param logAnalyticsWorkspaceId string

@description('Extension-specific values from values.extensions.yaml.')
param extensionValues object = {}

// ============================================================================
// Extension resources
// ============================================================================

var cosmosAccountName = '${appName}-${environment}-cosmos'
var databaseName = extensionValues.?cosmosDb.?databaseName ?? 'my-database'
var containers = extensionValues.?cosmosDb.?containers ?? []

// AVM: Cosmos DB Account
// See: https://github.com/Azure/bicep-registry-modules/tree/main/avm/res/document-db/database-account
module cosmosAccount 'br/public:avm/res/document-db/database-account:0.8.0' = {
  name: '${uniqueString(deployment().name)}-cosmos'
  params: {
    name: cosmosAccountName
    location: location
    // Serverless — no provisioned throughput
    capabilitiesToAdd: ['EnableServerless']
    sqlDatabases: [
      {
        name: databaseName
        containers: [for container in containers: {
          name: container.name
          paths: [container.partitionKey]
        }]
      }
    ]
    // Grant managed identity Cosmos DB Built-in Data Contributor role
    roleAssignments: [
      {
        principalId: managedIdentityPrincipalId
        roleDefinitionIdOrName: 'Cosmos DB Built-in Data Contributor'
        principalType: 'ServicePrincipal'
      }
    ]
    // Link diagnostics to the golden path Log Analytics workspace
    diagnosticSettings: [
      {
        workspaceResourceId: logAnalyticsWorkspaceId
        logCategoriesAndGroups: [
          { categoryGroup: 'allLogs' }
        ]
        metricCategories: [
          { category: 'Requests' }
        ]
      }
    ]
    tags: tags
  }
}

// ============================================================================
// Outputs — can be used by further extensions or referenced in CI/CD
// ============================================================================

@description('Cosmos DB account endpoint.')
output cosmosEndpoint string = cosmosAccount.outputs.endpoint

@description('Cosmos DB account name.')
output cosmosAccountName string = cosmosAccount.outputs.name
