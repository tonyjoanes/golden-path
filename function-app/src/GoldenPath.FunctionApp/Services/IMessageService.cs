using GoldenPath.FunctionApp.Models;

namespace GoldenPath.FunctionApp.Services;

/// <summary>
/// Defines the contract for processing messages received from Service Bus.
///
/// This is the primary extension point for squads — implement this interface
/// with your domain logic and register it in Program.cs.
///
/// The function trigger calls this once per message and handles the
/// Service Bus completion / dead-lettering based on the outcome.
/// </summary>
public interface IMessageService
{
    /// <summary>
    /// Processes a single message.
    /// </summary>
    /// <param name="message">The deserialised message from Service Bus.</param>
    /// <param name="cancellationToken">Cancellation token bound to the function invocation.</param>
    /// <exception cref="InvalidMessageException">
    /// Throw when the message is permanently invalid (will be dead-lettered, not retried).
    /// </exception>
    /// <exception cref="Exception">
    /// Any other exception is treated as a transient failure — the message will be
    /// abandoned and retried up to maxDeliveryCount times.
    /// </exception>
    Task ProcessAsync(ProcessingMessage message, CancellationToken cancellationToken = default);
}

/// <summary>
/// Thrown when a message is permanently invalid and should not be retried.
/// The message will be moved to the dead-letter queue with this error as the reason.
/// </summary>
public sealed class InvalidMessageException : Exception
{
    public InvalidMessageException(string message) : base(message) { }
    public InvalidMessageException(string message, Exception innerException) : base(message, innerException) { }
}
