using Azure.Messaging.ServiceBus;
using GoldenPath.FunctionApp.Models;
using GoldenPath.FunctionApp.Services;
using Microsoft.Azure.Functions.Worker;
using Microsoft.Extensions.Logging;

namespace GoldenPath.FunctionApp.Functions;

/// <summary>
/// Service Bus triggered function — the entry point for message processing.
///
/// Trigger configuration:
///   - Queue name: read from app setting %ServiceBus__QueueName% (set by IaC from values.yaml)
///   - Connection: ServiceBus__ prefix → uses managed identity (no connection string)
///     The Functions host resolves ServiceBus__fullyQualifiedNamespace +
///     ServiceBus__credential = managedidentity to authenticate.
///
/// Message handling:
///   - On success: message is completed (removed from queue)
///   - On processing failure: message is dead-lettered with the error reason
///   - Transient failures: message is abandoned (returns to queue for retry
///     up to maxDeliveryCount times, then auto dead-lettered)
/// </summary>
public class ServiceBusProcessor
{
    private readonly ILogger<ServiceBusProcessor> _logger;
    private readonly IMessageService _messageService;

    public ServiceBusProcessor(
        ILogger<ServiceBusProcessor> logger,
        IMessageService messageService)
    {
        _logger = logger;
        _messageService = messageService;
    }

    [Function(nameof(ServiceBusProcessor))]
    public async Task RunAsync(
        // %ServiceBus__QueueName% is resolved from the app setting at startup.
        // The double-underscore (__) denotes a nested config key (ServiceBus:QueueName)
        // which is how .NET configuration maps to environment variables.
        [ServiceBusTrigger(
            queueName: "%ServiceBus__QueueName%",
            Connection = "ServiceBus")]
        ServiceBusReceivedMessage message,
        ServiceBusMessageActions messageActions,
        CancellationToken cancellationToken)
    {
        using var scope = _logger.BeginScope(new Dictionary<string, object>
        {
            ["MessageId"] = message.MessageId,
            ["CorrelationId"] = message.CorrelationId ?? string.Empty,
            ["DeliveryCount"] = message.DeliveryCount,
            ["EnqueuedTime"] = message.EnqueuedTime
        });

        _logger.LogInformation(
            "Processing message {MessageId} (delivery attempt {DeliveryCount})",
            message.MessageId,
            message.DeliveryCount);

        try
        {
            var processingMessage = message.Body.ToObjectFromJson<ProcessingMessage>();

            if (processingMessage is null)
            {
                _logger.LogError("Message {MessageId} has null or unparseable body", message.MessageId);
                await messageActions.DeadLetterMessageAsync(
                    message,
                    deadLetterReason: "InvalidMessageBody",
                    deadLetterErrorDescription: "Message body could not be deserialised to ProcessingMessage",
                    cancellationToken: cancellationToken);
                return;
            }

            await _messageService.ProcessAsync(processingMessage, cancellationToken);

            await messageActions.CompleteMessageAsync(message, cancellationToken);

            _logger.LogInformation(
                "Message {MessageId} completed successfully",
                message.MessageId);
        }
        catch (InvalidMessageException ex)
        {
            // Permanent failure — message is invalid, no point retrying
            _logger.LogError(ex,
                "Message {MessageId} failed validation and will be dead-lettered",
                message.MessageId);

            await messageActions.DeadLetterMessageAsync(
                message,
                deadLetterReason: "ValidationFailed",
                deadLetterErrorDescription: ex.Message,
                cancellationToken: cancellationToken);
        }
        catch (Exception ex)
        {
            // Transient failure — abandon the message so it returns to the queue
            // for retry. After maxDeliveryCount attempts it will be auto dead-lettered.
            _logger.LogError(ex,
                "Transient error processing message {MessageId} — abandoning for retry",
                message.MessageId);

            await messageActions.AbandonMessageAsync(message, cancellationToken: cancellationToken);

            // Re-throw so Application Insights captures the exception with full context
            throw;
        }
    }
}
