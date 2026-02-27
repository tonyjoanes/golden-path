# Values Files

This directory contains configuration values for the golden path deployment, following a [Helm](https://helm.sh/docs/chart_template_guide/values_files/)-inspired pattern.

## How It Works

```
values.yaml              ← Golden path defaults (always applied)
    +
values.<env>.yaml        ← Environment-specific overrides
    =
Merged configuration → Bicep deployment parameters
```

The `scripts/merge-values.ps1` script merges the files and passes them to the Bicep deployment. The merge is a **deep merge**: any key you specify in an environment file overrides the same key from `values.yaml`.

## Workflow

```
┌─────────────────────────────────────────────────────┐
│                   Squad Workflow                     │
│                                                     │
│  1. Edit values.yaml with your app name and config  │
│  2. Adjust values.<env>.yaml per environment        │
│  3. Push to your branch → pipeline deploys          │
│                                                     │
│  Need something outside the golden path?            │
│  → See values/extensions/README.md                  │
└─────────────────────────────────────────────────────┘
```

## Files

| File | Purpose |
|------|---------|
| `values.yaml` | Base defaults — edit this for your app |
| `values.dev.yaml` | Dev environment overrides |
| `values.staging.yaml` | Staging environment overrides |
| `values.prod.yaml` | Production environment overrides |
| `extensions/` | Squad extensions for custom resources |

## Key Configuration Points

### `global.appName`
This prefix drives **all resource names** in Azure. For example, with `appName: "payments"` and `environment: "prod"`:
- Resource Group: `rg-payments-prod`
- Function App: `payments-prod-fa`
- Service Bus: `payments-prod-sb`
- App Config: `payments-prod-appconfig`

**Constraints:** lowercase, alphanumeric only, 2-20 characters.

### `serviceBus.queues`
Define all queues your application needs. The **first queue** in the list becomes the function trigger. Additional queues are available for output bindings or other consumers.

### `appConfiguration`
When enabled, the function app is automatically wired up to Azure App Configuration using managed identity (no connection strings). Store your non-secret application config there:

```bash
az appconfig kv set \
  --name payments-prod-appconfig \
  --key "MyApp:FeatureFlag" \
  --value "true" \
  --label prod
```

The function app reads from App Config at startup via `IConfiguration`.

### `extensions.enabled`
Set to `true` when you need Azure resources not provided by the golden path. See [extensions/README.md](extensions/README.md).
