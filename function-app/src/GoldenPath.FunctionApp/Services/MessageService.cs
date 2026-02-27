using GoldenPath.FunctionApp.Models;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;

namespace GoldenPath.FunctionApp.Services;

/// <summary>
/// Default (golden path) implementation of IMessageService.
///
/// Replace this with your own domain logic. The golden path implementation
/// demonstrates:
///   - Accessing configuration from App Configuration via IConfiguration
///   - Structured logging with meaningful properties
///   - Routing messages by type
///   - Distinguishing permanent vs transient failures
///
/// To wire up your own service, change the registration in Program.cs:
///   services.AddScoped<IMessageService, YourMessageService>();
/// </summary>
public sealed class MessageService : IMessageService
{
    private readonly ILogger<MessageService> _logger;
    private readonly IConfiguration _configuration;

    public MessageService(
        ILogger<MessageService> logger,
        IConfiguration configuration)
    {
        _logger = logger;
        _configuration = configuration;
    }

    public async Task ProcessAsync(ProcessingMessage message, CancellationToken cancellationToken = default)
    {
        _logger.LogInformation(
            "Handling message of type {MessageType} with id {MessageId}",
            message.Type,
            message.Id);

        // Example: read a setting from App Configuration (or local settings)
        // In App Configuration, store this as "GoldenPath:ExampleSetting"
        var exampleSetting = _configuration["GoldenPath:ExampleSetting"] ?? "default-value";
        _logger.LogDebug("Processing with setting: {Setting}", exampleSetting);

        // Route to a handler based on message type
        await (message.Type switch
        {
            "ExampleCreated" => HandleExampleCreatedAsync(message, cancellationToken),
            "ExampleUpdated" => HandleExampleUpdatedAsync(message, cancellationToken),
            _ => HandleUnknownTypeAsync(message, cancellationToken)
        });
    }

    private Task HandleExampleCreatedAsync(ProcessingMessage message, CancellationToken cancellationToken)
    {
        _logger.LogInformation("Handling ExampleCreated for {Id}", message.Id);
        // TODO: replace with your domain logic
        return Task.CompletedTask;
    }

    private Task HandleExampleUpdatedAsync(ProcessingMessage message, CancellationToken cancellationToken)
    {
        _logger.LogInformation("Handling ExampleUpdated for {Id}", message.Id);
        // TODO: replace with your domain logic
        return Task.CompletedTask;
    }

    private Task HandleUnknownTypeAsync(ProcessingMessage message, CancellationToken cancellationToken)
    {
        // Unknown message types are permanently invalid — dead-letter immediately
        // so they don't consume retries.
        throw new InvalidMessageException(
            $"Unknown message type '{message.Type}'. " +
            "Update MessageService to handle this type or dead-letter it intentionally.");
    }
}
