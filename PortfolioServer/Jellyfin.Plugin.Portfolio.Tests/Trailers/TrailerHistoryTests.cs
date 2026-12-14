using Jellyfin.Plugin.Portfolio.Trailers;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public sealed class TrailerHistoryTests : IDisposable
{
    private static readonly DateTimeOffset Now = new(2026, 12, 13, 4, 0, 0, TimeSpan.Zero);

    private readonly TemporaryFolder _folder = new();

    private string HistoryPath => Path.Combine(_folder.Path, "data", "trailers.json");

    public void Dispose() => _folder.Dispose();

    [Fact]
    public void StartsEmpty()
    {
        var history = TrailerHistory.Load(HistoryPath);

        Assert.False(history.IsSettled(Guid.NewGuid(), "https://youtu.be/abc"));
    }

    [Fact]
    public void KeepsWhatBecameOfEachTrailerAcrossRuns()
    {
        var item = Guid.NewGuid();
        TrailerHistory.Load(HistoryPath).Record(item, "https://youtu.be/abc", TrailerOutcome.Unavailable, Now);

        var history = TrailerHistory.Load(HistoryPath);

        Assert.True(history.IsSettled(item, "https://youtu.be/abc"));
        Assert.Equal(TrailerOutcome.Unavailable, history.OutcomeOf(item));
    }

    [Fact]
    public void TriesAnItemAfreshOnceItsTrailerChanges()
    {
        var item = Guid.NewGuid();
        var history = TrailerHistory.Load(HistoryPath);
        history.Record(item, "https://youtu.be/old", TrailerOutcome.Unavailable, Now);

        Assert.False(history.IsSettled(item, "https://youtu.be/new"));
    }

    [Fact]
    public void StartsOverFromAFileItCantRead()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(HistoryPath)!);
        File.WriteAllText(HistoryPath, "{ not json");

        var history = TrailerHistory.Load(HistoryPath);
        history.Record(Guid.NewGuid(), "https://youtu.be/abc", TrailerOutcome.Downloaded, Now);

        Assert.Single(Directory.EnumerateFiles(Path.GetDirectoryName(HistoryPath)!));
    }
}
