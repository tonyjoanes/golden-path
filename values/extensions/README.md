# Squad Extensions

The golden path covers the most common needs: Service Bus trigger, Function App, App Configuration, and observability. When you need something beyond this, use the **squad extension** pattern.

## The Extension Pattern

```
┌──────────────────────────────────────────────────────────────┐
│                    Golden Path (don't modify)                 │
│  identity → monitoring → storage → servicebus → appconfig    │
│                            → functionapp                     │
└──────────────────────────────┬───────────────────────────────┘
                               │ outputs passed to extensions
                               ▼
┌──────────────────────────────────────────────────────────────┐
│                  Your Squad Extension                         │
│  e.g. CosmosDB, Key Vault, Redis Cache, SQL Database...      │
│  Can reference golden path resources (identity, monitoring)  │
└──────────────────────────────────────────────────────────────┘
```

## How to Add an Extension

### Step 1: Enable extensions in your values file

```yaml
# values.yaml
extensions:
  enabled: true
```

### Step 2: Create your extension Bicep file

Copy the example and add your resources:

```bash
cp values/extensions/values.extensions.example.yaml values/extensions/values.extensions.yaml
cp infrastructure/squad-extensions/extension.example.bicep infrastructure/squad-extensions/extension.bicep
```

### Step 3: Define extension values

Edit `values/extensions/values.extensions.yaml`:

```yaml
# values/extensions/values.extensions.yaml
extensions:
  enabled: true
  cosmosDb:
    enabled: true
    databaseName: "my-database"
    containers:
      - name: "events"
        partitionKey: "/tenantId"
```

### Step 4: Implement in Bicep

Edit `infrastructure/squad-extensions/extension.bicep` to create your resources using the extension parameters and the golden path outputs (managed identity, monitoring workspace, etc.).

### Step 5: Add app settings to wire it up

In `values.yaml`, add app settings for your extension:

```yaml
functionApp:
  appSettings:
    - name: "CosmosDb__AccountEndpoint"
      value: "https://my-cosmos.documents.azure.com:443/"
```

## Extension Lifecycle

Extensions you build are **candidates for golden path promotion**. If multiple squads need the same resource, the platform team will:

1. Review the extension implementation
2. Add it to the golden path as a first-class option
3. Squads migrate by removing their extension and enabling the new golden path feature via `values.yaml`

This keeps extensions as a **temporary bridge**, not a permanent fork.

## Example Extensions

| Extension | Use Case |
|-----------|----------|
| `cosmos-db` | Document storage, event sourcing |
| `key-vault` | Secret management |
| `redis-cache` | Distributed caching |
| `sql-database` | Relational data |
| `event-grid` | Event fan-out to multiple subscribers |
| `api-management` | Expose function as managed API |
