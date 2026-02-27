using Azure.Messaging.ServiceBus;
using FluentAssertions;
using GoldenPath.FunctionApp.Functions;
using GoldenPath.FunctionApp.Models;
using GoldenPath.FunctionApp.Services;
using Microsoft.Extensions.Logging.Abstractions;
using Moq;
using System.Text;
using System.Text.Json;
using Xunit;

namespace GoldenPath.FunctionApp.Tests.Functions;

public sealed class ServiceBusProcessorTests
{
    private readonly Mock<IMessageService> _messageServiceMock = new(MockBehavior.Strict);
    private readonly ServiceBusProcessor _sut;

    public ServiceBusProcessorTests()
    {
        _sut = new ServiceBusProcessor(NullLogger<ServiceBusProcessor>.Instance, _messageServiceMock.Object);
    }

    private static ServiceBusReceivedMessage CreateMessage(ProcessingMessage payload, string messageId = "msg-001")
    {
        var body = BinaryData.FromString(JsonSerializer.Serialize(payload));
        // ServiceBusReceivedMessage cannot be new'd directly — use the factory method
        return ServiceBusModelFactory.ServiceBusReceivedMessage(
            body: body,
            messageId: messageId,
            correlationId: "corr-001",
            deliveryCount: 1);
    }

    private static ProcessingMessage DefaultMessage() => new()
    {
        Id = "payload-001",
        Type = "ExampleCreated",
        OccurredAt = DateTimeOffset.UtcNow,
        Payload = JsonDocument.Parse("{}").RootElement
    };

    [Fact]
    public async Task RunAsync_SuccessfulProcessing_CompletesMessage()
    {
        var message = CreateMessage(DefaultMessage());
        var actionsMock = new Mock<ServiceBusMessageActions>();

        _messageServiceMock
            .Setup(s => s.ProcessAsync(It.IsAny<ProcessingMessage>(), It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);

        actionsMock
            .Setup(a => a.CompleteMessageAsync(message, It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);

        await _sut.RunAsync(message, actionsMock.Object, CancellationToken.None);

        actionsMock.Verify(a => a.CompleteMessageAsync(message, It.IsAny<CancellationToken>()), Times.Once);
        actionsMock.Verify(a => a.DeadLetterMessageAsync(
            It.IsAny<ServiceBusReceivedMessage>(),
            It.IsAny<string>(),
            It.IsAny<string>(),
            It.IsAny<CancellationToken>()), Times.Never);
    }

    [Fact]
    public async Task RunAsync_InvalidMessageException_DeadLettersMessage()
    {
        var message = CreateMessage(DefaultMessage());
        var actionsMock = new Mock<ServiceBusMessageActions>();

        _messageServiceMock
            .Setup(s => s.ProcessAsync(It.IsAny<ProcessingMessage>(), It.IsAny<CancellationToken>()))
            .ThrowsAsync(new InvalidMessageException("Bad message"));

        actionsMock
            .Setup(a => a.DeadLetterMessageAsync(
                message,
                It.IsAny<string>(),
                It.IsAny<string>(),
                It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);

        await _sut.RunAsync(message, actionsMock.Object, CancellationToken.None);

        actionsMock.Verify(a => a.DeadLetterMessageAsync(
            message,
            "ValidationFailed",
            It.IsAny<string>(),
            It.IsAny<CancellationToken>()), Times.Once);

        actionsMock.Verify(a => a.CompleteMessageAsync(
            It.IsAny<ServiceBusReceivedMessage>(),
            It.IsAny<CancellationToken>()), Times.Never);
    }

    [Fact]
    public async Task RunAsync_TransientException_AbandonsMessageAndRethrows()
    {
        var message = CreateMessage(DefaultMessage());
        var actionsMock = new Mock<ServiceBusMessageActions>();

        _messageServiceMock
            .Setup(s => s.ProcessAsync(It.IsAny<ProcessingMessage>(), It.IsAny<CancellationToken>()))
            .ThrowsAsync(new TimeoutException("Downstream timeout"));

        actionsMock
            .Setup(a => a.AbandonMessageAsync(message, null, It.IsAny<CancellationToken>()))
            .Returns(Task.CompletedTask);

        var act = () => _sut.RunAsync(message, actionsMock.Object, CancellationToken.None);

        await act.Should().ThrowAsync<TimeoutException>();

        actionsMock.Verify(a => a.AbandonMessageAsync(
            message,
            null,
            It.IsAny<CancellationToken>()), Times.Once);
    }
}
