using System.Text.Json.Serialization;

namespace GoldenPath.FunctionApp.Models;

/// <summary>
/// Represents a message received from the Service Bus queue.
///
/// This is the golden path default — replace or extend with your own
/// domain-specific message schema.
///
/// Serialisation uses System.Text.Json (default for .NET 8 isolated worker).
/// </summary>
public sealed record ProcessingMessage
{
    /// <summary>Unique identifier for this message payload (not the Service Bus MessageId).</summary>
    [JsonPropertyName("id")]
    public required string Id { get; init; }

    /// <summary>Event or message type — used to route to the correct handler.</summary>
    [JsonPropertyName("type")]
    public required string Type { get; init; }

    /// <summary>ISO 8601 timestamp when the event occurred in the source system.</summary>
    [JsonPropertyName("occurredAt")]
    public required DateTimeOffset OccurredAt { get; init; }

    /// <summary>
    /// Flexible payload — the actual data for this message type.
    /// Use <see cref="System.Text.Json.JsonElement"/> for late-binding or
    /// replace with a strongly-typed property for known schemas.
    /// </summary>
    [JsonPropertyName("payload")]
    public required System.Text.Json.JsonElement Payload { get; init; }

    /// <summary>Correlation ID for distributed tracing (propagated from the producer).</summary>
    [JsonPropertyName("correlationId")]
    public string? CorrelationId { get; init; }
}
