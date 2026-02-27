using FluentAssertions;
using GoldenPath.FunctionApp.Models;
using GoldenPath.FunctionApp.Services;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging.Abstractions;
using Xunit;

namespace GoldenPath.FunctionApp.Tests.Services;

public sealed class MessageServiceTests
{
    private static MessageService CreateSut(Dictionary<string, string?>? config = null)
    {
        var configuration = new ConfigurationBuilder()
            .AddInMemoryCollection(config ?? new Dictionary<string, string?>())
            .Build();

        return new MessageService(NullLogger<MessageService>.Instance, configuration);
    }

    private static ProcessingMessage CreateMessage(string type, string id = "test-id") =>
        new()
        {
            Id = id,
            Type = type,
            OccurredAt = DateTimeOffset.UtcNow,
            Payload = System.Text.Json.JsonDocument.Parse("{}").RootElement
        };

    [Fact]
    public async Task ProcessAsync_ExampleCreated_CompletesSuccessfully()
    {
        var sut = CreateSut();
        var message = CreateMessage("ExampleCreated");

        var act = () => sut.ProcessAsync(message);

        await act.Should().NotThrowAsync();
    }

    [Fact]
    public async Task ProcessAsync_ExampleUpdated_CompletesSuccessfully()
    {
        var sut = CreateSut();
        var message = CreateMessage("ExampleUpdated");

        var act = () => sut.ProcessAsync(message);

        await act.Should().NotThrowAsync();
    }

    [Fact]
    public async Task ProcessAsync_UnknownType_ThrowsInvalidMessageException()
    {
        var sut = CreateSut();
        var message = CreateMessage("UnknownType");

        var act = () => sut.ProcessAsync(message);

        await act.Should()
            .ThrowAsync<InvalidMessageException>()
            .WithMessage("*UnknownType*");
    }

    [Fact]
    public async Task ProcessAsync_ReadsConfigurationSetting_WithoutThrowing()
    {
        var sut = CreateSut(new Dictionary<string, string?>
        {
            ["GoldenPath:ExampleSetting"] = "custom-value"
        });
        var message = CreateMessage("ExampleCreated");

        var act = () => sut.ProcessAsync(message);

        await act.Should().NotThrowAsync();
    }
}
