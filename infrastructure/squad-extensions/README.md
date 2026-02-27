# Squad Extensions — Bicep

This directory contains your squad's custom Azure resources that extend the golden path.

## When to Use This

When you need an Azure resource not provided by the golden path (e.g. Cosmos DB, Key Vault, Redis, SQL), create a `extension.bicep` here rather than modifying `main.bicep`.

## How It Works

When `extensionsEnabled: true` in your values file, the pipeline deploys `extension.bicep` **after** the golden path resources, passing all golden path outputs as inputs.

```
main.bicep (golden path)
    │
    └── outputs ──► extension.bicep (your squad)
                        │
                        ├── Can reference: managed identity, monitoring workspace,
                        │   storage account, service bus, app config store
                        │
                        └── Creates: Cosmos DB, Key Vault, Redis, SQL, etc.
```

## Setup

1. Set `extensions.enabled: true` in `values.yaml`
2. Copy `extension.example.bicep` to `extension.bicep`
3. Add your resources using AVM modules
4. Add any app settings your extension needs to `values.yaml`:

```yaml
functionApp:
  appSettings:
    - name: "CosmosDb__AccountEndpoint"
      value: "https://myapp-prod-cosmos.documents.azure.com:443/"
```

## Available Inputs (from golden path outputs)

Your `extension.bicep` receives these parameters automatically:

| Parameter | Description |
|-----------|-------------|
| `appName` | App name prefix |
| `environment` | Deployment environment |
| `location` | Azure region |
| `tags` | Common resource tags |
| `managedIdentityId` | User-assigned identity resource ID |
| `managedIdentityPrincipalId` | Principal ID for RBAC assignments |
| `logAnalyticsWorkspaceId` | Log Analytics workspace (link your resources) |
| `functionAppName` | Function App name |
| `extensionValues` | Your `values.extensions.yaml` as a parsed object |

## Extension Promotion

When the platform team promotes your extension to the golden path:

1. The feature becomes available via a new `values.yaml` key
2. You remove `extension.bicep` and update `values.yaml`
3. Your resources are managed by the golden path going forward

This keeps the golden path growing while giving squads immediate flexibility.
