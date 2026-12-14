using Jellyfin.Plugin.Portfolio.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public sealed class TrailerDownloaderTests : IDisposable
{
    private readonly TemporaryFolder _folder = new();
    private readonly FakeLibrary _library = new();
    private readonly FakeTools _ytDlp = new();
    private readonly ManualTime _time = new();
    private readonly YouTubeGate _youTube;
    private readonly TrailerDownloader _downloader;
    private readonly string _movies;

    public TrailerDownloaderTests()
    {
        _youTube = new YouTubeGate(_time);
        _downloader = new TrailerDownloader(_library, _ytDlp, _youTube, _time, NullLogger<TrailerDownloader>.Instance);
        _movies = _folder.Folder("media", "Movies");
        _library.Folders.Add(_movies);
    }

    private string WorkFolder => Path.Combine(_folder.Path, "work");

    private string HistoryPath => Path.Combine(_folder.Path, "data", "trailers.json");

    public void Dispose() => _folder.Dispose();

    [Fact]
    public async Task DownloadsATrailerIntoTheItemsTrailersFolder()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        var summary = await RunAsync();

        Assert.Equal("https://youtu.be/dune", File.ReadAllText(Path.Combine(dune.Folder, "trailers", "Trailer.mp4")));
        Assert.Equal(new TrailerRunSummary(1, 0, 0, 0, false), summary);
    }

    [Fact]
    public async Task HasTheServerLookAtTheFolderAgain()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync();

        Assert.Equal([dune.Id], _library.Refreshed);
    }

    [Fact]
    public async Task DownloadsTheOfficialTrailer()
    {
        Movie(
            "Dune (2021)",
            new RemoteTrailer("https://youtu.be/teaser", "Teaser"),
            new RemoteTrailer("https://youtu.be/official", "Official Trailer"));

        await RunAsync();

        Assert.Equal(["https://youtu.be/official"], _ytDlp.Downloads);
    }

    [Fact]
    public async Task DoesntAskAgainForWhatItHasDownloaded()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        await RunAsync();
        // Deleted since, as someone may not want it.
        Directory.Delete(Path.Combine(dune.Folder, "trailers"), recursive: true);

        await RunAsync();

        Assert.Single(_ytDlp.Downloads);
    }

    [Fact]
    public async Task DoesntAskAgainForWhatYouTubeWontGive()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.Fail("https://youtu.be/dune", "ERROR: [youtube] dune: Video unavailable");

        var summary = await RunAsync();
        await RunAsync();

        Assert.Single(_ytDlp.Downloads);
        Assert.Equal(new TrailerRunSummary(0, 0, 1, 0, false), summary);
    }

    [Fact]
    public async Task AsksAgainOnceAnItemsTrailerChanges()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/old");
        _ytDlp.Fail("https://youtu.be/old", "ERROR: [youtube] old: Video unavailable");
        await RunAsync();
        _library.Movies[0] = dune with { RemoteTrailers = [new RemoteTrailer("https://youtu.be/new", "Trailer")] };

        await RunAsync();

        Assert.Equal(["https://youtu.be/old", "https://youtu.be/new"], _ytDlp.Downloads);
    }

    [Fact]
    public async Task TriesAgainNextRunAfterAFailure()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.Fail("https://youtu.be/dune", "ERROR: unable to download video data: <urlopen error timed out>");

        var summary = await RunAsync();
        await RunAsync();

        Assert.Equal(2, _ytDlp.Downloads.Count);
        Assert.Equal(new TrailerRunSummary(0, 0, 0, 1, false), summary);
    }

    [Fact]
    public async Task StopsOnceYouTubeTurnsTheServerAway()
    {
        Movie("Arrival (2016)", "https://youtu.be/arrival");
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.Fail("https://youtu.be/arrival", "ERROR: [youtube] arrival: Sign in to confirm you're not a bot");

        var summary = await RunAsync();

        Assert.Equal(["https://youtu.be/arrival"], _ytDlp.Downloads);
        Assert.True(summary.WasBlocked);
    }

    [Fact]
    public async Task TriesWhatItWasTurnedAwayFromNextRun()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.Fail("https://youtu.be/dune", "ERROR: [youtube] dune: Sign in to confirm you're not a bot");

        await RunAsync();
        _time.Advance(YouTubeGate.BlockedFor);
        await RunAsync();

        Assert.Equal(2, _ytDlp.Downloads.Count);
    }

    [Fact]
    public async Task WaitsAnHourOnceYouTubeTurnsTheServerAway()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.Fail("https://youtu.be/dune", "ERROR: [youtube] dune: Sign in to confirm you're not a bot");

        await RunAsync();
        var summary = await RunAsync();

        Assert.Single(_ytDlp.Downloads);
        Assert.True(summary.WasBlocked);
    }

    [Fact]
    public async Task WaitsWhileYouTubeTurnsAwayTrailersStreamedOnRequest()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _youTube.Blocked();

        var summary = await RunAsync();

        Assert.Empty(_ytDlp.Downloads);
        Assert.True(summary.WasBlocked);
    }

    [Fact]
    public async Task TellsTrailersStreamedOnRequestWhenYouTubeTurnsTheServerAway()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.Fail("https://youtu.be/dune", "ERROR: [youtube] dune: This content isn't available, try again later");

        await RunAsync();

        Assert.Equal(YouTubeAnswer.Blocked, _youTube.LookUpOnRequest());
    }

    [Fact]
    public async Task LeavesNoEmptyTrailersFolderBehindAFailure()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.Fail("https://youtu.be/dune", "ERROR: [youtube] dune: Video unavailable");

        await RunAsync();

        Assert.False(Directory.Exists(Path.Combine(dune.Folder, "trailers")));
    }

    [Fact]
    public async Task ClearsWhatYtDlpLeftHalfDone()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync();

        Assert.False(Directory.Exists(Path.Combine(WorkFolder, "partial")));
    }

    [Fact]
    public async Task NeverPutsATrailerInALibrarysOwnFolder()
    {
        _library.Movies.Add(new TrailerCandidate(Guid.NewGuid(), "Loose", _movies, [new RemoteTrailer("https://youtu.be/loose", "Trailer")]));

        await RunAsync();

        Assert.Empty(_ytDlp.Downloads);
        Assert.False(Directory.Exists(Path.Combine(_movies, "trailers")));
    }

    [Fact]
    public async Task SkipsAnItemWhoseFolderIsGone()
    {
        _library.Movies.Add(new TrailerCandidate(Guid.NewGuid(), "Gone", Path.Combine(_movies, "Gone"), [new RemoteTrailer("https://youtu.be/gone", "Trailer")]));

        await RunAsync();

        Assert.Empty(_ytDlp.Downloads);
    }

    [Fact]
    public async Task SkipsAnItemWithNoTrailerOnYouTube()
    {
        Movie("Dune (2021)", new RemoteTrailer("https://vimeo.com/dune", "Trailer"));

        await RunAsync();

        Assert.Empty(_ytDlp.Downloads);
    }

    [Fact]
    public async Task HasTheServerFindATrailerPutThereSinceRatherThanDownloadingOne()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        var trailers = Directory.CreateDirectory(Path.Combine(dune.Folder, "trailers")).FullName;
        File.WriteAllText(Path.Combine(trailers, "Dune.mkv"), "someone's own");

        await RunAsync();

        Assert.Empty(_ytDlp.Downloads);
        Assert.Equal([dune.Id], _library.Refreshed);
    }

    [Fact]
    public async Task DownloadsOnlyTheKindsTheSettingsHaveOn()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _library.Shows.Add(new TrailerCandidate(Guid.NewGuid(), "Severance", _folder.Folder("media", "Shows", "Severance"), [new RemoteTrailer("https://youtu.be/severance", "Trailer")]));

        await RunAsync(movies: false);

        Assert.Equal(["https://youtu.be/severance"], _ytDlp.Downloads);
    }

    [Fact]
    public async Task ReportsItsProgressToTheEnd()
    {
        Movie("Arrival (2016)", "https://youtu.be/arrival");
        Movie("Dune (2021)", "https://youtu.be/dune");
        var progress = new RecordedProgress();

        await _downloader.RunAsync(Run(), progress, CancellationToken.None);

        Assert.Equal([0, 50, 100], progress.Values);
    }

    [Fact]
    public async Task RunsTheToolsItWasGiven()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync();

        var arguments = Assert.Single(_ytDlp.Runs);
        Assert.Contains("deno:/tools/deno", arguments);
        Assert.Contains("/usr/lib/jellyfin-ffmpeg", arguments);
    }

    private TrailerCandidate Movie(string name, string url) => Movie(name, new RemoteTrailer(url, "Trailer"));

    private TrailerCandidate Movie(string name, params RemoteTrailer[] trailers)
    {
        var movie = new TrailerCandidate(Guid.NewGuid(), name, _folder.Folder("media", "Movies", name), trailers);
        _library.Movies.Add(movie);
        return movie;
    }

    private TrailerRun Run(bool movies = true, bool shows = true, bool clips = false, ToneMapping? toneMapping = null) =>
        new(movies, shows, clips, FakeTools.YtDlpPath, "/tools/deno", FakeTools.FfmpegPath, toneMapping, WorkFolder, HistoryPath);

    private Task<TrailerRunSummary> RunAsync(bool movies = true, bool shows = true, bool clips = false, ToneMapping? toneMapping = null) =>
        _downloader.RunAsync(Run(movies, shows, clips, toneMapping), new RecordedProgress(), CancellationToken.None);
}
