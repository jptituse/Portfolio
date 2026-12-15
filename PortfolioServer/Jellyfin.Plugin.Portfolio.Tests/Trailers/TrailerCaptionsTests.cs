using Jellyfin.Plugin.Portfolio.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public sealed class TrailerCaptionsTests : IDisposable
{
    private static readonly CaptionLanguage Spanish = new("spa", ["es"]);
    private static readonly CaptionLanguage English = new("eng", ["en"]);
    private static readonly CaptionLanguage French = new("fre", ["fr"]);

    private readonly TemporaryFolder _folder = new();
    private readonly FakeLibrary _library = new();
    private readonly FakeTools _ytDlp = new();
    private readonly ManualTime _time = new();
    private readonly YouTubeGate _youTube;
    private readonly TrailerDownloader _downloader;

    public TrailerCaptionsTests()
    {
        _youTube = new YouTubeGate(_time);
        _downloader = new TrailerDownloader(_library, _ytDlp, _youTube, _time, NullLogger<TrailerDownloader>.Instance);
        _library.Folders.Add(_folder.Folder("media", "Movies"));
        // H.264 already, so nothing is converted.
        _ytDlp.ProbedStreams = FakeTools.Probe("h264", "aac");
    }

    private string WorkFolder => Path.Combine(_folder.Path, "work");

    private string HistoryPath => Path.Combine(_folder.Path, "data", "trailers.json");

    public void Dispose() => _folder.Dispose();

    [Fact]
    public async Task FetchesADownloadedTrailersCaptionsBesideIt()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        var summary = await RunAsync(Spanish, English);

        var trailers = Path.Combine(dune.Folder, "trailers");
        Assert.Equal("1\n00:00:01,000 --> 00:00:03,000\nes\n\n", File.ReadAllText(Path.Combine(trailers, "Trailer.spa.srt")));
        Assert.Equal("1\n00:00:01,000 --> 00:00:03,000\nen\n\n", File.ReadAllText(Path.Combine(trailers, "Trailer.eng.srt")));
        Assert.Equal(1, summary.Captioned);
        Assert.Equal([dune.Id], _library.Refreshed);
    }

    [Fact]
    public async Task FetchesThemFromWhatTheDownloadFoundAskingYouTubeNothingMore()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync(Spanish, English);

        Assert.Equal(["https://youtu.be/dune"], _ytDlp.Downloads);
        Assert.Empty(_ytDlp.CaptionLookups);
        Assert.Equal([["es", "en"]], _ytDlp.CaptionFetches);
        Assert.Empty(Directory.EnumerateFiles(YtDlp.InfoFolder(WorkFolder)));
    }

    [Fact]
    public async Task DoesntAskAgainInALanguageYouTubeHasNoneIn()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync(Spanish, French);
        await RunAsync(Spanish, French);

        Assert.False(File.Exists(Path.Combine(dune.Folder, "trailers", "Trailer.fre.srt")));
        Assert.Single(_ytDlp.CaptionFetches);
        Assert.Empty(_ytDlp.CaptionLookups);
    }

    [Fact]
    public async Task FetchesNothingWithoutLanguages()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync();

        Assert.Empty(_ytDlp.CaptionFetches);
        Assert.DoesNotContain("--write-info-json", _ytDlp.Runs.Single());
    }

    [Fact]
    public async Task FetchesTheCaptionsOfTrailersDownloadedBefore()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        await RunAsync();
        _library.Movies.Clear();

        var summary = await RunAsync(Spanish);

        Assert.Equal(["https://youtu.be/dune"], _ytDlp.CaptionLookups);
        Assert.True(File.Exists(Path.Combine(dune.Folder, "trailers", "Trailer.spa.srt")));
        Assert.Equal(1, summary.Captioned);
    }

    [Fact]
    public async Task FetchesALanguageSomeoneChoseSince()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        await RunAsync(Spanish);
        _library.Movies.Clear();

        await RunAsync(Spanish, English);
        await RunAsync(Spanish, English);

        Assert.Equal([["es"], ["en"]], _ytDlp.CaptionFetches);
        Assert.True(File.Exists(Path.Combine(dune.Folder, "trailers", "Trailer.eng.srt")));
    }

    [Fact]
    public async Task TriesCaptionsThatFailedAgainNextRun()
    {
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.CaptionError = "ERROR: Unable to download video subtitles for 'es': HTTP Error 500";
        await RunAsync(Spanish);
        _library.Movies.Clear();
        _ytDlp.CaptionError = null;

        var summary = await RunAsync(Spanish);

        Assert.Equal(2, _ytDlp.CaptionFetches.Count);
        Assert.Equal(1, summary.Captioned);
        Assert.False(summary.WasBlocked);
    }

    [Fact]
    public async Task StopsOnceYouTubeTurnsTheServerAwayFetchingCaptions()
    {
        Movie("Arrival (2016)", "https://youtu.be/arrival");
        Movie("Dune (2021)", "https://youtu.be/dune");
        _ytDlp.CaptionError = "ERROR: Unable to download video subtitles for 'es': HTTP Error 429: Too Many Requests";

        var summary = await RunAsync(Spanish);

        Assert.True(summary.WasBlocked);
        Assert.Equal(["https://youtu.be/arrival"], _ytDlp.Downloads);
        Assert.True(_youTube.IsBlocked);
    }

    [Fact]
    public async Task LooksUpAtMostSoManyTrailersDownloadedBeforeARun()
    {
        for (var index = 0; index < TrailerDownloader.MostCaptionLookups + 2; index++)
        {
            Movie($"Movie {index}", $"https://youtu.be/{index}");
        }

        await RunAsync();
        _library.Movies.Clear();

        await RunAsync(Spanish);

        Assert.Equal(TrailerDownloader.MostCaptionLookups, _ytDlp.CaptionLookups.Count);
    }

    private TrailerCandidate Movie(string name, string url)
    {
        var movie = new TrailerCandidate(Guid.NewGuid(), name, _folder.Folder("media", "Movies", name), [new RemoteTrailer(url, "Trailer")]);
        _library.Movies.Add(movie);
        _library.ItemFolders[movie.Id] = movie.Folder;
        return movie;
    }

    private Task<TrailerRunSummary> RunAsync(params CaptionLanguage[] languages) =>
        _downloader.RunAsync(
            new TrailerRun(true, true, false, FakeTools.YtDlpPath, "/tools/deno", FakeTools.FfmpegPath, null, WorkFolder, HistoryPath, FakeTools.FfprobePath, languages),
            new RecordedProgress(),
            CancellationToken.None);
}
