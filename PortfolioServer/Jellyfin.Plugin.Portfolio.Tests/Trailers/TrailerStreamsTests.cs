using Jellyfin.Plugin.Portfolio.Api;
using Jellyfin.Plugin.Portfolio.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Trailers;

public sealed class TrailerStreamsTests : IDisposable
{
    private const string Dune = "8g18jFHCLXk";
    private const string Arrival = "tFMo3UJ4B4g";
    private const string Sicario = "G-Ny1Sw3qiI";

    private readonly TemporaryFolder _folder = new();
    private readonly ManualTime _time = new();
    private readonly FakeStreamTools _tools = new();
    private readonly YouTubeGate _youTube;
    private readonly List<TrailerStreams> _streams = [];
    private readonly FakeCaptionLanguages _languages = new();

    public TrailerStreamsTests() => _youTube = new YouTubeGate(_time);

    private string CacheFolder => Path.Combine(_folder.Path, "cache");

    public void Dispose()
    {
        _tools.ReleaseAll();
        foreach (var streams in _streams)
        {
            streams.Dispose();
        }

        Task.WhenAll(_streams.Select(streams => streams.AllStreaming())).Wait(TimeSpan.FromSeconds(10));
        _folder.Dispose();
    }

    [Fact]
    public async Task StreamsATrailerOnceTwoSegmentsAreThere()
    {
        var streams = Streams();

        Assert.Equal(TrailerStreamState.Preparing, streams.Start(Dune).State);
        var status = await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);

        Assert.Equal(new TrailerStreamStatus(TrailerStreamState.Ready, 150.5), status);
        Assert.Equal([Dune], _tools.Lookups);
        Assert.Contains("#EXT-X-START:TIME-OFFSET=0", streams.Playlist(Dune, "?ApiKey=abc"), StringComparison.Ordinal);
        Assert.Contains("segment00000.m4s?ApiKey=abc", streams.Playlist(Dune, "?ApiKey=abc"), StringComparison.Ordinal);
    }

    [Fact]
    public async Task FetchesATrailersCaptionsOnceItsLookedUp()
    {
        var streams = Streams();
        await StreamAsync(streams, Dune);

        var file = await streams.CaptionsAsync(Dune, "spa", CancellationToken.None);

        Assert.Equal(Path.Combine(CacheFolder, Dune, "Trailer.spa.srt"), file);
        Assert.Equal("1\n00:00:01,000 --> 00:00:03,000\nes\n\n", File.ReadAllText(file!));
        Assert.Equal([["es"]], _tools.CaptionFetches);
        // From what was found as it was looked up, asking YouTube nothing more.
        Assert.Equal([Dune], _tools.Lookups);
    }

    [Fact]
    public async Task KeepsATrailersCaptions()
    {
        var streams = Streams();
        await StreamAsync(streams, Dune);

        await streams.CaptionsAsync(Dune, "spa", CancellationToken.None);
        await streams.CaptionsAsync(Dune, "spa", CancellationToken.None);

        Assert.Single(_tools.CaptionFetches);
    }

    [Fact]
    public async Task FetchesCaptionsWhileTheTrailerStreams()
    {
        _tools.Hold(Dune);
        var streams = Streams();
        streams.Start(Dune);

        var captions = streams.CaptionsAsync(Dune, "eng", CancellationToken.None);
        await Eventually(() => _tools.IsStreaming(Dune));
        var file = await captions;

        Assert.Equal([["en"]], _tools.CaptionFetches);
        Assert.Equal(Path.Combine(CacheFolder, Dune, "Trailer.eng.srt"), file);
    }

    [Fact]
    public async Task HasNoCaptionsWhereYouTubeHasNoneInTheLanguage()
    {
        _tools.AutomaticCaptions = [];
        var streams = Streams();
        await StreamAsync(streams, Dune);

        Assert.Null(await streams.CaptionsAsync(Dune, "spa", CancellationToken.None));
        Assert.Null(await streams.CaptionsAsync(Dune, "spa", CancellationToken.None));
        Assert.Empty(_tools.CaptionFetches);
    }

    [Fact]
    public async Task HasNoCaptionsForATrailerNotStreamed()
    {
        Assert.Null(await Streams().CaptionsAsync(Dune, "spa", CancellationToken.None));
        Assert.Null(await Streams().CaptionsAsync("not an id", "spa", CancellationToken.None));
        Assert.Empty(_tools.Lookups);
    }

    [Fact]
    public async Task LooksATrailerUpAgainOnceItsCaptionLinksStopWorking()
    {
        _tools.CaptionsExpire = _time.GetUtcNow().AddMinutes(1).ToUnixTimeSeconds();
        var streams = Streams();
        await StreamAsync(streams, Dune);
        _tools.CaptionsExpire = _time.GetUtcNow().AddHours(6).ToUnixTimeSeconds();

        Assert.NotNull(await streams.CaptionsAsync(Dune, "spa", CancellationToken.None));
        Assert.Equal([Dune, Dune], _tools.Lookups);
    }

    [Fact]
    public async Task CropsTheBlackBarsOfAStreamedTrailer()
    {
        _tools.PictureSize = (1920, 1080);
        _tools.CropLog = FakeTools.CropLog(1920, 1080, top: 138);

        await StreamAsync(Streams(), Dune);

        var stream = _tools.Streams.Single().ToList();
        Assert.Equal("libx264", stream[stream.IndexOf("-c:v") + 1]);
        Assert.StartsWith("crop=1920:804:0:138,", stream[stream.IndexOf("-vf") + 1], StringComparison.Ordinal);
        // Read at five points, each from YouTube's servers as yt-dlp said, its headers and all.
        var detection = _tools.Detections.Single().ToList();
        Assert.Equal(5, detection.Count(argument => argument == "-i"));
        Assert.Equal("15.05", detection[detection.IndexOf("-ss") + 1]);
        Assert.Equal("https://rr1.googlevideo.com/videoplayback?itag=137", detection[detection.IndexOf("-i") + 1]);
        Assert.Equal("Mozilla/5.0 (test)", detection[detection.IndexOf("-user_agent") + 1]);
    }

    [Fact]
    public async Task KeepsH264WithoutBarsAsItIs()
    {
        _tools.PictureSize = (1920, 1080);
        _tools.CropLog = FakeTools.CropLog(1920, 1080, top: 0);

        await StreamAsync(Streams(), Dune);

        var stream = _tools.Streams.Single().ToList();
        Assert.Equal("copy", stream[stream.IndexOf("-c:v") + 1]);
        Assert.Single(_tools.Detections);
    }

    [Fact]
    public async Task StreamsWithItsBarsWhenTheyCantBeFoundInTime()
    {
        _tools.PictureSize = (1920, 1080);
        _tools.DetectionFails = true;

        await StreamAsync(Streams(), Dune);

        var stream = _tools.Streams.Single().ToList();
        Assert.Equal("copy", stream[stream.IndexOf("-c:v") + 1]);
    }

    [Fact]
    public async Task PlaysBeforeItsAllThere()
    {
        _tools.Hold(Dune);
        var streams = Streams();

        var status = await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);

        Assert.Equal(TrailerStreamState.Ready, status.State);
        Assert.DoesNotContain("#EXT-X-ENDLIST", streams.Playlist(Dune, string.Empty), StringComparison.Ordinal);
        _tools.Release(Dune);
        await Eventually(() => streams.Playlist(Dune, string.Empty)?.Contains("#EXT-X-ENDLIST", StringComparison.Ordinal) == true);
    }

    [Fact]
    public async Task KeepsATrailerOnceItsAllThere()
    {
        await StreamAsync(Streams(), Dune);

        // As after the server restarts.
        var status = Streams().Start(Dune);

        Assert.Equal(new TrailerStreamStatus(TrailerStreamState.Ready, 150.5), status);
        Assert.Single(_tools.Lookups);
    }

    [Fact]
    public async Task LooksUpATrailerStreamingAlreadyOnce()
    {
        _tools.Hold(Dune);
        var streams = Streams();

        streams.Start(Dune);
        await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);
        streams.Start(Dune);

        Assert.Single(_tools.Lookups);
    }

    [Fact]
    public async Task StreamsAtMostTwoAtOnce()
    {
        _tools.Hold(Dune);
        _tools.Hold(Arrival);
        var streams = Streams();
        streams.Start(Dune);
        streams.Start(Arrival);

        Assert.Equal(TrailerStreamState.Busy, streams.Start(Sicario).State);

        _tools.Release(Dune);
        await streams.StreamingTask(Dune);
        Assert.Equal(TrailerStreamState.Preparing, streams.Start(Sicario).State);
    }

    [Fact]
    public void LooksUpNoMoreThanItMayInAnHour()
    {
        for (var lookup = 0; lookup < YouTubeGate.OnRequestHourlyLimit; lookup++)
        {
            _youTube.LookUpOnRequest();
        }

        Assert.Equal(TrailerStreamState.Busy, Streams().Start(Dune).State);
        Assert.Empty(_tools.Lookups);
    }

    [Fact]
    public async Task RemembersATrailerYouTubeWontGiveForADay()
    {
        _tools.Fail(Dune, "ERROR: [youtube] 8g18jFHCLXk: Video unavailable. This video has been removed by the uploader");
        var streams = Streams();

        var status = await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);
        var again = streams.Start(Dune);
        _time.Advance(TrailerStreams.UnavailableFor);
        var tomorrow = streams.Start(Dune);

        Assert.Equal(TrailerStreamState.Unavailable, status.State);
        Assert.Equal(TrailerStreamState.Unavailable, again.State);
        Assert.Equal(TrailerStreamState.Preparing, tomorrow.State);
    }

    [Fact]
    public async Task AsksYouTubeNothingForAnHourOnceItTurnsTheServerAway()
    {
        _tools.Fail(Dune, "ERROR: [youtube] 8g18jFHCLXk: Sign in to confirm you're not a bot");
        var streams = Streams();

        var status = await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);
        var another = streams.Start(Arrival);
        _time.Advance(YouTubeGate.BlockedFor);
        var later = streams.Start(Arrival);

        Assert.Equal(TrailerStreamState.Blocked, status.State);
        Assert.Equal(TrailerStreamState.Blocked, another.State);
        Assert.False(_youTube.IsBlocked);
        Assert.Equal(TrailerStreamState.Preparing, later.State);
        await Eventually(() => _tools.Lookups.Count == 2);
    }

    [Fact]
    public async Task TriesAFailedTrailerAgainAfterAFewMinutes()
    {
        _tools.FailToStream(Dune);
        var streams = Streams();

        var status = await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);
        var again = streams.Start(Dune);
        _time.Advance(TrailerStreams.FailedFor);
        var later = streams.Start(Dune);

        Assert.Equal(TrailerStreamState.Failed, status.State);
        Assert.False(Directory.Exists(Path.Combine(CacheFolder, Dune)));
        Assert.Equal(TrailerStreamState.Failed, again.State);
        Assert.Equal(TrailerStreamState.Preparing, later.State);
    }

    [Fact]
    public async Task StreamsNothingTooLongToBeATrailer()
    {
        _tools.Lasts(Dune, TimeSpan.FromHours(2));
        var streams = Streams();

        var status = await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);

        Assert.Equal(TrailerStreamState.Unavailable, status.State);
        Assert.Empty(_tools.Streamed);
    }

    [Fact]
    public async Task StreamsNothingWithoutItsTools()
    {
        var streams = Streams(tools: false);

        var status = await streams.WaitUntilPlayableAsync(Dune, TimeSpan.FromSeconds(10), CancellationToken.None);

        Assert.Equal(TrailerStreamState.Failed, status.State);
        Assert.Empty(_tools.Lookups);
    }

    [Fact]
    public async Task ForgetsATrailerNotAskedForInAWeek()
    {
        var streams = Streams();
        await StreamAsync(streams, Dune);
        await StreamAsync(streams, Arrival);
        _time.Advance(TimeSpan.FromDays(3));
        streams.Playlist(Dune, string.Empty);
        _time.Advance(TrailerStreams.KeptFor - TimeSpan.FromDays(1));

        await StreamAsync(streams, Sicario);

        Assert.True(Directory.Exists(Path.Combine(CacheFolder, Dune)), "Asked for 6 days ago");
        Assert.False(Directory.Exists(Path.Combine(CacheFolder, Arrival)), "Asked for 9 days ago");
    }

    [Fact]
    public async Task KeepsTheCacheWithinItsSize()
    {
        // Room for two.
        var streams = Streams(mostKept: 2 * FakeStreamTools.TrailerSize);
        await StreamAsync(streams, Dune);
        _time.Advance(TimeSpan.FromMinutes(1));
        await StreamAsync(streams, Arrival);
        _time.Advance(TimeSpan.FromMinutes(1));
        streams.Playlist(Dune, string.Empty);
        _time.Advance(TimeSpan.FromMinutes(1));

        await StreamAsync(streams, Sicario);
        _time.Advance(TimeSpan.FromMinutes(1));
        await StreamAsync(streams, "dQw4w9WgXcQ");

        Assert.True(Directory.Exists(Path.Combine(CacheFolder, Dune)), "Asked for again since");
        Assert.False(Directory.Exists(Path.Combine(CacheFolder, Arrival)), "Asked for longest ago");
    }

    [Fact]
    public async Task DeletesWhatWasLeftHalfDone()
    {
        var leftover = Path.Combine(CacheFolder, Arrival);
        Directory.CreateDirectory(leftover);
        File.WriteAllText(Path.Combine(leftover, "segment00000.m4s"), "half");

        await StreamAsync(Streams(), Dune);

        Assert.False(Directory.Exists(leftover));
        Assert.Equal(TrailerStreamState.Preparing, Streams().Start(Arrival).State);
    }

    [Fact]
    public async Task ServesOnlyItsOwnFiles()
    {
        var streams = Streams();
        await StreamAsync(streams, Dune);

        Assert.Equal(Path.Combine(CacheFolder, Dune, "segment00001.m4s"), streams.StreamFile(Dune, "segment00001.m4s"));
        Assert.NotNull(streams.StreamFile(Dune, "init.mp4"));
        Assert.Null(streams.StreamFile(Dune, "segment00099.m4s"));
        Assert.Null(streams.StreamFile(Dune, "complete"));
        Assert.Null(streams.StreamFile(Dune, "stream.m3u8"));
        Assert.Null(streams.StreamFile("..", "init.mp4"));
        Assert.Null(streams.StreamFile(Arrival, "init.mp4"));
        Assert.Null(streams.Playlist("../../etc", string.Empty));
    }

    [Fact]
    public void TakesOnlyYouTubeVideoIds()
    {
        Assert.True(TrailerStreams.IsVideoId(Dune));
        Assert.True(TrailerStreams.IsVideoId("a-b_c-d_e-f"));
        Assert.False(TrailerStreams.IsVideoId("8g18jFHCLX"));
        Assert.False(TrailerStreams.IsVideoId("../8g18jFHC"));
        Assert.False(TrailerStreams.IsVideoId("8g18jFHCLXk "));
        Assert.Throws<ArgumentException>(() => Streams().Start("../../../etc"));
    }

    [Fact]
    public void LooksUpTheVideoTheAppAskedFor()
    {
        var arguments = YtDlp.LookupArguments(Dune, "/work", "/tools/deno");

        Assert.Equal($"https://www.youtube.com/watch?v={Dune}", arguments[^1]);
        Assert.Equal("--", arguments[^2]);
        Assert.Contains("--dump-json", arguments);
        Assert.Contains(Path.Combine("/work", "cache"), arguments);
        Assert.DoesNotContain("--sleep-requests", arguments);
    }

    [Fact]
    public void LooksUpTheLargestPictureUpTo1080pThenH264()
    {
        var arguments = YtDlp.LookupArguments(Dune, "/work", "/tools/deno").ToList();

        Assert.Equal("bv*[height<=1080][format_id!$=-sr]+ba/b[height<=1080]/bv*+ba/b", arguments[arguments.IndexOf("--format") + 1]);
        Assert.Equal("lang,res:1080,vcodec:h264,acodec:aac", arguments[arguments.IndexOf("--format-sort") + 1]);
    }

    [Theory]
    [InlineData(TrailerStreamState.Unavailable, 404)]
    [InlineData(TrailerStreamState.Busy, 503)]
    [InlineData(TrailerStreamState.Blocked, 503)]
    [InlineData(TrailerStreamState.Preparing, 504)]
    [InlineData(TrailerStreamState.Failed, 502)]
    public void SaysWhyTheresNoPlaylist(TrailerStreamState state, int statusCode)
    {
        Assert.Equal(statusCode, PortfolioController.StatusCodeFor(state));
    }

    private TrailerStreams Streams(bool tools = true, long mostKept = TrailerStreams.MostKept)
    {
        var streams = new TrailerStreams(
            new FakeTrailerTools(tools),
            _languages,
            _tools,
            _youTube,
            CacheFolder,
            Path.Combine(_folder.Path, "work"),
            mostKept,
            _time,
            NullLogger<TrailerStreams>.Instance);
        _streams.Add(streams);
        return streams;
    }

    private static async Task StreamAsync(TrailerStreams streams, string videoId)
    {
        streams.Start(videoId);
        await streams.StreamingTask(videoId);
        Assert.Equal(TrailerStreamState.Ready, streams.Start(videoId).State);
    }

    private static async Task Eventually(Func<bool> condition)
    {
        var waited = System.Diagnostics.Stopwatch.StartNew();
        while (!condition())
        {
            Assert.True(waited.Elapsed < TimeSpan.FromSeconds(10), "Never happened");
            await Task.Delay(20);
        }
    }
}

/// <summary>yt-dlp, Deno and ffmpeg's paths, or none.</summary>
internal sealed class FakeTrailerTools(bool exists) : ITrailerTools
{
    public Task<TrailerToolPaths?> GetAsync(TimeSpan maxAge, CancellationToken cancellationToken) =>
        Task.FromResult(exists ? new TrailerToolPaths(FakeTools.YtDlpPath, "/tools/deno", FakeTools.FfmpegPath) : null);
}

/// <summary>
/// yt-dlp looking trailers up, as YouTube would answer, and ffmpeg streaming them: it writes two segments,
/// then waits while a test holds it, then writes the rest.
/// </summary>
internal sealed class FakeStreamTools : IProcessRunner
{
    /// <summary>A little more than a fake trailer takes of the cache: its three files, playlist, lookup and marker.</summary>
    public const long TrailerSize = 2600;

    private readonly Lock _lock = new();
    private readonly Dictionary<string, string> _errors = [];
    private readonly Dictionary<string, TimeSpan> _lengths = [];
    private readonly HashSet<string> _failing = [];
    private readonly Dictionary<string, TaskCompletionSource> _holds = [];
    private readonly HashSet<string> _streaming = [];

    public List<string> Lookups { get; } = [];

    /// <summary>Gets or sets YouTube's own captions of every trailer, by yt-dlp's names.</summary>
    public string[] AutomaticCaptions { get; set; } = ["es", "en-orig", "en"];

    /// <summary>Gets or sets when the links to every trailer's captions stop working, in seconds since 1970.</summary>
    public long CaptionsExpire { get; set; } = 1_900_000_000;

    /// <summary>Gets yt-dlp's names of the captions it fetched, each run's.</summary>
    public List<IReadOnlyList<string>> CaptionFetches { get; } = [];

    public List<string> Streamed { get; } = [];

    /// <summary>Gets or sets the size yt-dlp says each picture is, else none, when no bars are looked for.</summary>
    public (int Width, int Height)? PictureSize { get; set; }

    /// <summary>Gets or sets what cropdetect logs for every trailer.</summary>
    public string CropLog { get; set; } = string.Empty;

    /// <summary>Gets or sets a value indicating whether looking for bars fails.</summary>
    public bool DetectionFails { get; set; }

    /// <summary>Gets each run of ffmpeg's arguments that looked for black bars.</summary>
    public List<IReadOnlyList<string>> Detections { get; } = [];

    /// <summary>Gets each run of ffmpeg's arguments that streamed a trailer.</summary>
    public List<IReadOnlyList<string>> Streams { get; } = [];

    public void Fail(string videoId, string error) => _errors[videoId] = error;

    public void FailToStream(string videoId) => _failing.Add(videoId);

    public void Lasts(string videoId, TimeSpan length) => _lengths[videoId] = length;

    public void Hold(string videoId) => _holds[videoId] = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);

    public void Release(string videoId) => _holds[videoId].TrySetResult();

    public void ReleaseAll()
    {
        foreach (var hold in _holds.Values)
        {
            hold.TrySetResult();
        }
    }

    public bool IsStreaming(string videoId)
    {
        lock (_lock)
        {
            return _streaming.Contains(videoId);
        }
    }

    public async Task<ProcessResult> RunAsync(string fileName, IReadOnlyList<string> arguments, TimeSpan timeout, CancellationToken cancellationToken)
    {
        if (fileName == FakeTools.YtDlpPath && arguments.Contains("--load-info-json"))
        {
            lock (_lock)
            {
                return FakeCaptions.Fetch(arguments, CaptionFetches, null);
            }
        }

        if (fileName == FakeTools.YtDlpPath)
        {
            var videoId = arguments[^1][^11..];
            lock (_lock)
            {
                Lookups.Add(videoId);
            }

            if (_errors.TryGetValue(videoId, out var error))
            {
                return new ProcessResult(1, string.Empty, error);
            }

            var duration = _lengths.TryGetValue(videoId, out var length) ? length.TotalSeconds : 150.5;
            var json = System.Text.Json.Nodes.JsonNode.Parse(YtDlpJson.Separate(duration: duration, width: PictureSize?.Width ?? 0, height: PictureSize?.Height ?? 0))!.AsObject();
            var captions = System.Text.Json.Nodes.JsonNode.Parse(FakeCaptions.Info(automatic: AutomaticCaptions, expire: CaptionsExpire))!.AsObject();
            json["subtitles"] = captions["subtitles"]!.DeepClone();
            json["automatic_captions"] = captions["automatic_captions"]!.DeepClone();
            return new ProcessResult(0, json.ToJsonString().Replace("abcdefghijk", videoId, StringComparison.Ordinal), string.Empty);
        }

        if (BlackBars.IsDetection(arguments))
        {
            lock (_lock)
            {
                Detections.Add(arguments);
            }

            return DetectionFails ? new ProcessResult(-1, string.Empty, "Stopped after 00:00:20.") : new ProcessResult(0, string.Empty, CropLog);
        }

        var folder = Path.GetDirectoryName(arguments[^1])!;
        var id = Path.GetFileName(folder);
        lock (_lock)
        {
            Streams.Add(arguments);
            Streamed.Add(id);
            _streaming.Add(id);
        }

        try
        {
            if (_failing.Contains(id))
            {
                File.WriteAllText(Path.Combine(folder, "init.mp4"), new string('i', 100));
                return new ProcessResult(1, string.Empty, "Connection reset by peer");
            }

            File.WriteAllText(Path.Combine(folder, "init.mp4"), new string('i', 100));
            File.WriteAllText(Path.Combine(folder, "segment00000.m4s"), new string('0', 100));
            File.WriteAllText(Path.Combine(folder, "segment00001.m4s"), new string('1', 100));
            File.WriteAllText(arguments[^1], TrailerStreamPlanTests.FfmpegPlaylist(complete: false));
            if (_holds.TryGetValue(id, out var hold))
            {
                await hold.Task.WaitAsync(cancellationToken);
            }

            File.WriteAllText(arguments[^1], TrailerStreamPlanTests.FfmpegPlaylist(complete: true));
            return new ProcessResult(0, string.Empty, string.Empty);
        }
        finally
        {
            lock (_lock)
            {
                _streaming.Remove(id);
            }
        }
    }
}
