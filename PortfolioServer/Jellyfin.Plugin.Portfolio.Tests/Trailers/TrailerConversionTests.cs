using Jellyfin.Plugin.Portfolio.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

/// <summary>
/// Downloaded trailers made H.264 at the size they came, so an Apple TV decodes them in hardware, and without
/// the black bars burned into them.
/// </summary>
public sealed class TrailerConversionTests : IDisposable
{
    private readonly TemporaryFolder _folder = new();
    private readonly FakeLibrary _library = new();
    private readonly FakeTools _tools = new();
    private readonly ManualTime _time = new();
    private readonly TrailerDownloader _downloader;

    public TrailerConversionTests()
    {
        _downloader = new TrailerDownloader(_library, _tools, new YouTubeGate(_time), _time, NullLogger<TrailerDownloader>.Instance);
        _library.Folders.Add(_folder.Folder("media", "Movies"));
    }

    private string WorkFolder => Path.Combine(_folder.Path, "work");

    private string HistoryPath => Path.Combine(_folder.Path, "data", "trailers.json");

    public void Dispose() => _folder.Dispose();

    [Fact]
    public async Task MakesADownloadedVP9TrailerH264InItsPlace()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        var summary = await RunAsync();

        Assert.Equal("H.264 of https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        Assert.Single(Directory.EnumerateFiles(Path.Combine(dune.Folder, "trailers")));
        Assert.Equal(new TrailerRunSummary(1, 0, 0, 0, false, Converted: 1), summary);
        // Once, after it's H.264, so the server never lists it as it came.
        Assert.Equal([dune.Id], _library.Refreshed);
        Assert.Empty(Directory.EnumerateFiles(WorkFolder));
    }

    [Fact]
    public async Task LeavesAnH264TrailerAsItCameAndDoesntLookAgain()
    {
        _tools.ProbedStreams = FakeTools.Probe("h264", "aac");
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        var summary = await RunAsync();
        await RunAsync();

        Assert.Equal("https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        Assert.Empty(_tools.Conversions);
        Assert.Single(_tools.Probes);
        Assert.Equal(0, summary.Converted);
    }

    [Fact]
    public async Task LeavesAnHdrTrailerAsItCame()
    {
        _tools.ProbedStreams = FakeTools.Probe("vp9", "opus", transfer: "smpte2084");
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync();

        Assert.Equal("https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        Assert.Empty(_tools.Conversions);
    }

    [Fact]
    public async Task CropsTheBlackBarsAsItConverts()
    {
        _tools.ProbedStreams = FakeTools.Probe("vp9", "aac", width: 3840, height: 2160);
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.HasBars(TrailerPath(dune), 3840, 2160, top: 276);

        await RunAsync();

        Assert.Equal("crop=3840:1608:0:276,format=yuv420p", After(_tools.Conversions.Single().ToList(), "-vf"));
    }

    [Fact]
    public async Task CropsAnH264TrailerWithBlackBarsToo()
    {
        _tools.ProbedStreams = FakeTools.Probe("h264", "aac");
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.HasBars(TrailerPath(dune), 1920, 1080, top: 138);

        var summary = await RunAsync();

        Assert.Equal("H.264 of https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        Assert.Equal("crop=1920:804:0:138,format=yuv420p", After(_tools.Conversions.Single().ToList(), "-vf"));
        Assert.Equal(1, summary.Converted);
    }

    [Fact]
    public async Task LooksForBarsAtNinePointsThroughTheTrailer()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync();

        var detection = _tools.Detections.Single().ToList();
        var points = detection.Select((argument, index) => (argument, index)).Where(pair => pair.argument == "-ss").Select(pair => detection[pair.index + 1]).ToList();
        // 150.5 s in nine parts, from the middle of the first.
        Assert.Equal(["8.361", "25.083", "41.806", "58.528", "75.25", "91.972", "108.694", "125.417", "142.139"], points);
        Assert.All(detection.Select((argument, index) => (argument, index)).Where(pair => pair.argument == "-i"), pair => Assert.Equal(TrailerPath(dune), detection[pair.index + 1]));
    }

    [Fact]
    public async Task LeavesAnHdrTrailerWithBarsAsItCame()
    {
        _tools.ProbedStreams = FakeTools.Probe("vp9", "opus", transfer: "smpte2084");
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.HasBars(TrailerPath(dune), 1920, 1080, top: 138);

        await RunAsync();

        Assert.Empty(_tools.Detections);
        Assert.Empty(_tools.Conversions);
    }

    [Fact]
    public async Task LeavesAnH264TrailerOfUnknownLengthAsItCame()
    {
        _tools.ProbedStreams = FakeTools.Probe("h264", "aac", duration: null);
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.HasBars(TrailerPath(dune), 1920, 1080, top: 138);

        await RunAsync();

        Assert.Empty(_tools.Detections);
        Assert.Empty(_tools.Conversions);
    }

    [Fact]
    public async Task ConvertsTrailersDownloadedBeforeWithoutAskingYouTubeAgain()
    {
        // Downloaded before the server converted them.
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        await RunAsync(ffprobe: null);
        Assert.Equal("https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        _library.Refreshed.Clear();

        var summary = await RunAsync();

        Assert.Equal("H.264 of https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        Assert.Single(_tools.Downloads);
        Assert.Equal(new TrailerRunSummary(0, 0, 0, 0, false, Converted: 1), summary);
        Assert.Equal([dune.Id], _library.Refreshed);
    }

    [Fact]
    public async Task StillConvertsThoseDownloadedBeforeWhenYouTubeTurnsTheServerAway()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        await RunAsync(ffprobe: null);
        Movie("Arrival (2016)", "https://youtu.be/arrival");
        _tools.Fail("https://youtu.be/arrival", "ERROR: [youtube] arrival: Sign in to confirm you're not a bot");

        var summary = await RunAsync();

        Assert.True(summary.WasBlocked);
        Assert.Equal(1, summary.Converted);
        Assert.Equal("H.264 of https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
    }

    [Fact]
    public async Task LeavesATrailerFfmpegCantConvertAsItCameAndDoesntTryAgain()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        _tools.CantConvert(TrailerPath(dune));

        var summary = await RunAsync();
        await RunAsync();

        Assert.Equal("https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        Assert.Single(_tools.Conversions);
        Assert.Equal(new TrailerRunSummary(1, 0, 0, 1, false), summary);
        Assert.Equal(TrailerConversionOutcome.Failed, TrailerHistory.Load(HistoryPath).ConversionOf(dune.Id));
    }

    [Fact]
    public async Task ConvertsNothingWithoutTheServersFfprobe()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");

        await RunAsync(ffprobe: null);

        Assert.Equal("https://youtu.be/dune", File.ReadAllText(TrailerPath(dune)));
        Assert.Empty(_tools.Probes);
        Assert.Equal([dune.Id], TrailerHistory.Load(HistoryPath).DownloadsToConvert());
    }

    [Fact]
    public async Task LooksForATrailerDeletedSinceAgainNextRun()
    {
        var dune = Movie("Dune (2021)", "https://youtu.be/dune");
        await RunAsync(ffprobe: null);
        File.Delete(TrailerPath(dune));

        await RunAsync();

        Assert.Empty(_tools.Probes);
        Assert.Equal([dune.Id], TrailerHistory.Load(HistoryPath).DownloadsToConvert());
    }

    [Fact]
    public void ReadsTheFirstPictureAndSoundFfprobeSays()
    {
        var probe = TrailerConversion.Probe("""
            {"streams": [
                {"codec_name": "vp9", "codec_type": "video", "color_transfer": "bt709", "width": 3840, "height": 2160},
                {"codec_name": "opus", "codec_type": "audio"},
                {"codec_name": "aac", "codec_type": "audio"}
            ], "format": {"duration": "150.500000"}}
            """);

        Assert.Equal(new TrailerProbe("vp9", "opus", IsHdr: false, 3840, 2160, TimeSpan.FromSeconds(150.5)), probe);
        Assert.False(probe!.IsKept(null));
        var h264 = TrailerConversion.Probe(FakeTools.Probe("h264", "aac"))!;
        Assert.True(h264.IsKept(null));
        Assert.False(h264.IsKept(new PictureCrop(1920, 804, 0, 138)));
        var hdr = TrailerConversion.Probe(FakeTools.Probe("av1", "aac", transfer: "arib-std-b67"))!;
        Assert.True(hdr.IsHdr);
        Assert.True(hdr.IsKept(new PictureCrop(1920, 804, 0, 138)));
        Assert.Null(TrailerConversion.Probe("""{"streams": [{"codec_name": "aac", "codec_type": "audio"}]}"""));
        Assert.Null(TrailerConversion.Probe("not json"));
    }

    [Fact]
    public void EncodesH264AtTheSizeItCameKeepingAacSound()
    {
        var arguments = TrailerConversion.Arguments("/in/Trailer.mp4", "/work/out.mp4", new TrailerProbe("vp9", "aac", false)).ToList();

        Assert.Equal("libx264", After(arguments, "-c:v"));
        Assert.Equal("high", After(arguments, "-profile:v"));
        Assert.Equal("format=yuv420p", After(arguments, "-vf"));
        Assert.Equal("copy", After(arguments, "-c:a"));
        Assert.Equal("+faststart", After(arguments, "-movflags"));
        Assert.Equal("/in/Trailer.mp4", After(arguments, "-i"));
        Assert.Equal("/work/out.mp4", arguments[^1]);
        // Never scaled.
        Assert.DoesNotContain(arguments, argument => argument.Contains("scale", StringComparison.Ordinal));
    }

    [Fact]
    public void MakesOtherSoundAac()
    {
        var arguments = TrailerConversion.Arguments("/in/Trailer.mp4", "/work/out.mp4", new TrailerProbe("vp9", "opus", false)).ToList();

        Assert.Equal("aac", After(arguments, "-c:a"));
    }

    private static string After(List<string> arguments, string option) => arguments[arguments.IndexOf(option) + 1];

    private static string TrailerPath(TrailerCandidate item) => Path.Combine(item.Folder, "trailers", "Trailer.mp4");

    private TrailerCandidate Movie(string name, string url)
    {
        var movie = new TrailerCandidate(Guid.NewGuid(), name, _folder.Folder("media", "Movies", name), [new RemoteTrailer(url, "Trailer")]);
        _library.Movies.Add(movie);
        return movie;
    }

    private Task<TrailerRunSummary> RunAsync(string? ffprobe = FakeTools.FfprobePath) =>
        _downloader.RunAsync(
            new TrailerRun(true, true, false, FakeTools.YtDlpPath, "/tools/deno", FakeTools.FfmpegPath, null, WorkFolder, HistoryPath, ffprobe),
            new RecordedProgress(),
            CancellationToken.None);
}
