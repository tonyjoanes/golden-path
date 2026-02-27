// =============================================================================
// Module: Service Bus Namespace
// AVM: br/public:avm/res/service-bus/namespace
// =============================================================================
//
// Creates a Service Bus namespace with queues (and optionally topics) as
// defined in values.yaml. The managed identity is granted the
// 'Azure Service Bus Data Receiver' role for the trigger queue.
//
// =============================================================================

@description('Service Bus namespace name.')
param namespaceName string

@description('Azure region.')
param location string

@description('Namespace SKU. Basic (no topics), Standard, or Premium.')
@allowed(['Basic', 'Standard', 'Premium'])
param skuName string = 'Standard'

@description('Queues to create. See values.yaml for schema.')
param queues array = []

@description('Topics to create (requires Standard or Premium SKU).')
param topics array = []

@description('Principal ID of the managed identity to grant Data Receiver role.')
param managedIdentityPrincipalId string

@description('Resource tags.')
param tags object = {}

// Map values.yaml queue config to AVM queue schema
var mappedQueues = [for queue in queues: {
  name: queue.name
  maxSizeInMegabytes: queue.?maxSizeInMegabytes ?? 1024
  maxDeliveryCount: queue.?maxDeliveryCount ?? 10
  lockDuration: queue.?lockDuration ?? 'PT1M'
  defaultMessageTimeToLive: queue.?defaultMessageTimeToLive ?? 'P14D'
  deadLetteringOnMessageExpiration: queue.?deadLetteringOnMessageExpiration ?? true
  // Enable duplicate detection on Standard+ SKU
  requiresDuplicateDetection: false
}]

// AVM: Service Bus Namespace
module serviceBusNamespace 'br/public:avm/res/service-bus/namespace:0.9.0' = {
  name: '${uniqueString(deployment().name)}-sb'
  params: {
    name: namespaceName
    location: location
    skuName: skuName
    queues: mappedQueues
    topics: topics
    // Grant managed identity access to receive messages (trigger)
    roleAssignments: [
      {
        principalId: managedIdentityPrincipalId
        roleDefinitionIdOrName: 'Azure Service Bus Data Receiver'
        principalType: 'ServicePrincipal'
      }
      // Also grant sender role so the function can dead-letter and requeue
      {
        principalId: managedIdentityPrincipalId
        roleDefinitionIdOrName: 'Azure Service Bus Data Sender'
        principalType: 'ServicePrincipal'
      }
    ]
    tags: tags
  }
}

// ============================================================================
// Outputs
// ============================================================================

@description('Service Bus namespace name.')
output namespaceName string = serviceBusNamespace.outputs.name

@description('Service Bus namespace resource ID.')
output namespaceId string = serviceBusNamespace.outputs.resourceId

@description('Fully-qualified domain name of the namespace (used for managed identity auth).')
output namespaceFqdn string = '${namespaceName}.servicebus.windows.net'
