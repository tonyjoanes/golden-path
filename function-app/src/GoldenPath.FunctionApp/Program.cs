using Azure.Identity;
using GoldenPath.FunctionApp.Services;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

// ============================================================================
// Host configuration for the .NET isolated worker
// ============================================================================
//
// Key design decisions:
//
//  1. MANAGED IDENTITY AUTH — DefaultAzureCredential is used throughout.
//     - In Azure: resolves to the user-assigned managed identity (AZURE_CLIENT_ID)
//     - Locally: resolves to Azure CLI / Visual Studio / VS Code credentials
//     - No connection strings or secrets are ever stored in config
//
//  2. APP CONFIGURATION — When AppConfigurationEndpoint is set, all configuration
//     is loaded from Azure App Configuration on startup. Squads store their
//     non-secret config there and reference it via IConfiguration.
//
//  3. DEPENDENCY INJECTION — Add your services in ConfigureServices.
//     The IMessageService is the primary extension point for squads.
//
// ============================================================================

var credential = new DefaultAzureCredential(new DefaultAzureCredentialOptions
{
    // When running in Azure, this tells DefaultAzureCredential to use the
    // specific user-assigned managed identity (set via AZURE_CLIENT_ID app setting).
    // Without this, it would pick any available identity on the host.
    ManagedIdentityClientId = Environment.GetEnvironmentVariable("AZURE_CLIENT_ID")
});

var host = new HostBuilder()
    .ConfigureFunctionsWorkerDefaults()
    .ConfigureAppConfiguration((context, config) =>
    {
        // Load configuration from Azure App Configuration if endpoint is provided.
        // This runs after the default configuration sources (environment variables,
        // host.json, local.settings.json) so App Config values take precedence.
        var builtConfig = config.Build();
        var appConfigEndpoint = builtConfig["AppConfigurationEndpoint"];

        if (!string.IsNullOrWhiteSpace(appConfigEndpoint))
        {
            config.AddAzureAppConfiguration(options =>
            {
                options
                    .Connect(new Uri(appConfigEndpoint), credential)
                    // Load all keys with no label (base config)
                    .Select("*")
                    // Load environment-specific keys (e.g. dev, prod labels)
                    .Select("*", context.HostingEnvironment.EnvironmentName)
                    // Enable feature flags
                    .UseFeatureFlags();
            });
        }
    })
    .ConfigureServices((context, services) =>
    {
        // Application Insights — wired automatically via APPLICATIONINSIGHTS_CONNECTION_STRING
        services.AddApplicationInsightsTelemetryWorkerService();
        services.ConfigureFunctionsApplicationInsights();

        // Register the credential for DI — allows services to use it for
        // authenticated calls to other Azure services (e.g. Cosmos, Key Vault)
        services.AddSingleton<Azure.Core.TokenCredential>(credential);

        // ── Register your services here ───────────────────────────────────
        // IMessageService is the primary processing interface.
        // Replace MessageService with your own implementation.
        services.AddScoped<IMessageService, MessageService>();
    })
    .Build();

await host.RunAsync();
