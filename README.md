# Azure Function App Golden Path

A production-ready template for an Azure C# Function App with a Service Bus trigger, built on [Azure Verified Modules (AVM)](https://azure.github.io/Azure-Verified-Modules/) and driven by a Helm-inspired values file pattern.

## What This Is

A **golden path** gives squads a pre-built, opinionated starting point that encodes platform standards so teams can focus on their domain logic rather than infrastructure decisions. This golden path provides:

- A **C# Azure Function App** (isolated worker, .NET 8) triggered by a Service Bus queue
- **Bicep IaC** using Azure Verified Modules — no hand-rolled ARM resources
- **Passwordless auth** throughout — managed identity for all Azure service connections
- **Values files** (Helm-inspired) as the single config interface for squads — no Bicep knowledge required

---

## Repository Structure

```
.
├── function-app/          # C# Azure Function App (modify this for your domain)
│   ├── GoldenPath.sln
│   └── src/
│       ├── GoldenPath.FunctionApp/
│       │   ├── Functions/
│       │   │   └── ServiceBusProcessor.cs   ← trigger entrypoint
│       │   ├── Services/
│       │   │   ├── IMessageService.cs       ← implement this for your logic
│       │   │   └── MessageService.cs        ← golden path default
│       │   ├── Models/
│       │   │   └── ProcessingMessage.cs     ← replace with your schema
│       │   └── Program.cs                   ← DI + App Config wiring
│       └── GoldenPath.FunctionApp.Tests/
│
├── infrastructure/        # Bicep IaC — owned by platform team
│   ├── main.bicep         ← orchestrator
│   └── modules/           ← AVM-backed modules
│       ├── identity.bicep
│       ├── monitoring.bicep
│       ├── storage.bicep
│       ├── servicebus.bicep
│       ├── appconfig.bicep
│       └── functionapp.bicep
│
├── values/                ← YOUR CONFIGURATION LIVES HERE
│   ├── values.yaml        ← edit this
│   ├── values.dev.yaml    ← dev overrides
│   ├── values.staging.yaml
│   └── values.prod.yaml
│
└── scripts/
    ├── deploy.ps1          ← run this to deploy
    └── merge-values.ps1    ← values merger
```

---

## Quick Start

### 1. Configure your values

Edit `values/values.yaml`:

```yaml
global:
  appName: "payments"        # ← change this
  location: "uksouth"
  tags:
    squad: "payments-team"
    costCenter: "98765"

serviceBus:
  sku: "Standard"
  queues:
    - name: "payment-events"  # ← your queue name
      maxDeliveryCount: 10

functionApp:
  hostingPlan: "consumption"
```

### 2. Implement your message handler

Replace `MessageService.cs` with your domain logic:

```csharp
// Services/PaymentMessageService.cs
public class PaymentMessageService : IMessageService
{
    public async Task ProcessAsync(ProcessingMessage message, CancellationToken ct)
    {
        var payment = message.Payload.Deserialize<PaymentEvent>();
        // your logic here
    }
}
```

Register it in `Program.cs`:

```csharp
services.AddScoped<IMessageService, PaymentMessageService>();
```

### 3. Deploy

```powershell
# Install prerequisite
Install-Module powershell-yaml -Scope CurrentUser

# Preview changes (no deployment)
./scripts/deploy.ps1 -Environment dev -ResourceGroupName rg-payments-dev -WhatIf

# Deploy infrastructure
./scripts/deploy.ps1 -Environment dev -ResourceGroupName rg-payments-dev

# Deploy infrastructure + function app code
./scripts/deploy.ps1 -Environment dev -ResourceGroupName rg-payments-dev -DeployApp
```

---

## How Values Files Work

Inspired by [Helm values files](https://helm.sh/docs/chart_template_guide/values_files/), this pattern gives squads a single, clean interface for all configuration.

```
values.yaml          ← base defaults (always applied)
    +
values.dev.yaml      ← environment overrides (only differing values)
    =
Merged config ──► Bicep parameters ──► Azure deployment
```

**The key rule:** only put values in `values.<env>.yaml` that *differ* from `values.yaml`. This keeps environment files small and highlights what actually changes between environments.

### What gets deployed per environment

| Resource | dev | staging | prod |
|----------|-----|---------|------|
| Service Bus SKU | Standard | Standard | Premium |
| Hosting Plan | Consumption | Consumption | Premium |
| App Config SKU | Free | Standard | Standard |
| Log Retention | 30 days | 60 days | 90 days |

---

## Infrastructure (Bicep + AVM)

All Azure resources use [Azure Verified Modules](https://azure.github.io/Azure-Verified-Modules/) — Microsoft's official, well-tested Bicep modules from the public registry (`br/public:avm/...`).

### Resources Deployed

```
┌─────────────────────────────────────────────────────────────┐
│                      Resource Group                          │
│                                                             │
│  ┌──────────────┐                                           │
│  │ User-Assigned│ ← single identity for all services        │
│  │   Identity   │                                           │
│  └──────┬───────┘                                           │
│         │ RBAC roles assigned to                            │
│         ▼                                                   │
│  ┌─────────────┐   ┌─────────────┐   ┌──────────────────┐  │
│  │ Service Bus │   │App Config   │   │ Storage Account  │  │
│  │ Namespace   │   │   Store     │   │ (runtime state)  │  │
│  │  + Queue(s) │   │             │   │                  │  │
│  └─────────────┘   └─────────────┘   └──────────────────┘  │
│         │                 │                    │            │
│         └─────────────────┴────────────────────┘           │
│                           │ connected via managed identity  │
│                           ▼                                 │
│  ┌─────────────────────────────────────┐                    │
│  │         Function App                │                    │
│  │  (Service Bus trigger, .NET 8)      │────► App Insights  │
│  └─────────────────────────────────────┘                    │
└─────────────────────────────────────────────────────────────┘
```

### No Connection Strings

Every service connection uses **managed identity** (passwordless):

| Service | Auth method |
|---------|------------|
| Storage Account | `AzureWebJobsStorage__credential=managedidentity` |
| Service Bus | `ServiceBus__credential=managedidentity` |
| App Configuration | `DefaultAzureCredential` via `Azure.Identity` |

---

## Need Something Not in the Golden Path?

The golden path is intentionally opinionated. Squads interact with infrastructure exclusively through values files — no Bicep modifications are expected or needed.

If you need an Azure resource that isn't provided (Cosmos DB, Key Vault, Redis, SQL, etc.), **raise an issue in the platform repo** rather than adding it yourself.

### Why escalation instead of self-service Bicep?

- **Consistency** — every squad using Cosmos DB gets the same security baseline, diagnostics wiring, and identity setup
- **Visibility** — the platform team maintains a clear picture of what infrastructure is running across the organisation
- **No snowflakes** — squad-owned Bicep diverges over time and creates maintenance burden

### What the platform team will do

1. Evaluate the request and add the resource as a first-class golden path option
2. Expose it via a values file flag (e.g. `cosmosDb.enabled: true`)
3. All squads that need it adopt it the same way — by editing `values.yaml`

### In the meantime

If you need something urgently, the platform team may provide a temporary standalone Bicep snippet to deploy manually, outside the golden path pipeline, while the proper integration is built.

---

## Local Development

### Prerequisites

- [.NET 8 SDK](https://dot.net)
- [Azure Functions Core Tools v4](https://docs.microsoft.com/azure/azure-functions/functions-run-local)
- [Azurite](https://docs.microsoft.com/azure/storage/common/storage-use-azurite) (local storage emulator)
- [Azure CLI](https://docs.microsoft.com/cli/azure/install-azure-cli)

### Running locally

```bash
# Start Azurite (local storage)
azurite --location /tmp/azurite --debug /tmp/azurite.log &

# Configure local settings (connect to your dev Service Bus)
# Edit function-app/src/GoldenPath.FunctionApp/local.settings.json

# Run the function
cd function-app
func start --csharp
```

For the Service Bus connection locally, you can either:
- Use a real Azure Service Bus namespace and `az login` (DefaultAzureCredential resolves to your CLI account)
- Use the Service Bus emulator (see [Microsoft docs](https://docs.microsoft.com/azure/service-bus-messaging/overview-emulator))

---

## CI/CD

Two GitHub Actions workflows are included:

| Workflow | Trigger | What it does |
|----------|---------|-------------|
| `infrastructure.yml` | Push to `main` (infra/values changes) | Validates Bicep, deploys infra dev → staging → prod |
| `function-app.yml` | Push to `main` (app changes) | Builds, tests, deploys app dev → staging → prod |

Both workflows use **OIDC federated identity** (no stored Azure credentials). Configure in GitHub:

**Secrets** (per environment):
- `AZURE_CLIENT_ID` — service principal / app registration client ID
- `AZURE_TENANT_ID` — Azure AD tenant ID
- `AZURE_SUBSCRIPTION_ID` — target subscription

**Variables** (per environment):
- `RESOURCE_GROUP_DEV` / `_STAGING` / `_PROD` — resource group names
- `FUNCTION_APP_NAME_DEV` / `_STAGING` / `_PROD` — function app names

**Environment protection rules** (recommended):
- `staging` and `prod` environments: require reviewer approval before deployment

---

## Design Principles

| Principle | How it's implemented |
|-----------|---------------------|
| **Squads own domain logic** | `IMessageService` is the only interface squads need to implement |
| **Platform owns infra defaults** | `main.bicep` and modules are not modified by squads |
| **Config drives everything** | All Azure resource config comes from `values.yaml` — no hardcoded values in Bicep |
| **No secrets in code** | Managed identity throughout; no connection strings in app settings |
| **Escalate, don't fork** | Squads raise requests in the platform repo; new capabilities are added as first-class values options for all squads |
| **Observable by default** | App Insights + Log Analytics wired automatically |
| **Security by default** | Storage: no public blob access, HTTPS only, TLS 1.2+; Function App: HTTPS only |
