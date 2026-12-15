using System.Globalization;
using System.Text.RegularExpressions;
using MediaBrowser.Common.Configuration;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>Where a trailer streamed on request has got to.</summary>
public enum TrailerStreamState
{
    /// <summary>Being looked up, or not enough of it is there yet to start playing.</summary>
    Preparing,

    /// <summary>Enough of it is there to start playing, or all of it.</summary>
    Ready,

    /// <summary>As many trailers are being streamed, or have been looked up in the last hour, as may be. Ask again later.</summary>
    Busy,

    /// <summary>YouTube turned the server away lately, so nothing is asked of it for a while.</summary>
    Blocked,

    /// <summary>YouTube won't give it, or it's too long to be a trailer. Not asked again for a day.</summary>
    Unavailable,

    /// <summary>It couldn't be streamed. Not asked again for a few minutes.</summary>
    Failed,
}

/// <summary>Where a trailer streamed on request has got to, for the app.</summary>
/// <param name="State">Where it has got to.</param>
/// <param name="DurationSeconds">How long the trailer is, once it's known.</param>
public sealed record TrailerStreamStatus(TrailerStreamState State, double? DurationSeconds = null);

/// <summary>
/// Streams trailers on YouTube through the server, for titles the app shows that the server doesn't have:
/// yt-dlp finds the trailer's picture and sound on YouTube, and the server's ffmpeg writes them in HLS into the
/// server's cache as they come, which the player starts on once two segments are there. YouTube's links only
/// work from the server's address and for some hours, and above 360p its picture and sound come apart, so the
/// app can't be handed them. Each trailer is kept, so seeing it again starts at once, until it's gone unwatched
/// for <see cref="KeptFor"/> or the cache passes <see cref="MostKept"/>.
/// </summary>
public sealed partial class TrailerStreams : IDisposable
{
    /// <summary>How many trailers may be streaming from YouTube at once, mine.</summary>
    internal const int MostAtOnce = 2;

    /// <summary>How long a trailer is kept since it was last asked for, mine.</summary>
    internal static readonly TimeSpan KeptFor = TimeSpan.FromDays(7);

    /// <summary>How much of the cache trailers may take, mine: a 1080p trailer is about 50 MB.</summary>
    internal const long MostKept = 2L << 30;

    /// <summary>The longest video streamed as a trailer, as long as a downloaded one may take.</summary>
    internal static readonly TimeSpan LongestTrailer = TimeSpan.FromMinutes(15);

    /// <summary>How long a trailer YouTube won't give isn't asked for again, mine.</summary>
    internal static readonly TimeSpan UnavailableFor = TimeSpan.FromDays(1);

    /// <summary>How long a trailer that failed isn't asked for again, mine.</summary>
    internal static readonly TimeSpan FailedFor = TimeSpan.FromMinutes(10);

    /// <summary>How long yt-dlp may take to look a trailer up.</summary>
    internal static readonly TimeSpan LookupTimeout = TimeSpan.FromMinutes(1);

    /// <summary>The file that says a trailer is all there, holding its length, and whose time says when it was last asked for.</summary>
    internal const string CompleteName = "complete";

    /// <summary>The file a trailer's lookup is kept in, as yt-dlp printed it, for its captions to be fetched from.</summary>
    internal const string InfoName = "info.json";

    /// <summary>How long fetching a trailer's captions may take, mine.</summary>
    internal static readonly TimeSpan CaptionsTimeout = TimeSpan.FromMinutes(1);

    /// <summary>How long before YouTube's links to a trailer's captions stop working it's looked up again instead, mine.</summary>
    internal static readonly TimeSpan CaptionLinksMargin = TimeSpan.FromMinutes(5);

    private readonly ITrailerTools _tools;
    private readonly ICaptionLanguages _captionLanguages;
    private readonly IProcessRunner _processRunner;
    private readonly YouTubeGate _youTube;
    private readonly TimeProvider _timeProvider;
    private readonly ILogger<TrailerStreams> _logger;
    private readonly string _cacheFolder;
    private readonly string _workFolder;
    private readonly long _mostKept;
    private readonly Lock _lock = new();
    private readonly Dictionary<string, Streaming> _streaming = [];
    private readonly Dictionary<string, (TrailerStreamState State, DateTimeOffset Until)> _refused = [];
    private readonly SemaphoreSlim _lookups = new(1, 1);
    private readonly Dictionary<string, Task<string?>> _captions = [];
    private readonly SemaphoreSlim _captionFetches = new(MostAtOnce, MostAtOnce);
    private readonly CancellationTokenSource _stopping = new();

    /// <summary>Initializes a new instance of the <see cref="TrailerStreams"/> class.</summary>
    /// <param name="tools">yt-dlp, Deno and the server's ffmpeg.</param>
    /// <param name="captionLanguages">The server's languages, for YouTube's codes of a trailer's captions'.</param>
    /// <param name="processRunner">What runs them.</param>
    /// <param name="youTube">Whether YouTube is turning the server away, and how many trailers have been looked up lately.</param>
    /// <param name="applicationPaths">The server's cache and temporary folders.</param>
    /// <param name="timeProvider">The time.</param>
    /// <param name="logger">Where it says what it did.</param>
    public TrailerStreams(
        ITrailerTools tools,
        ICaptionLanguages captionLanguages,
        IProcessRunner processRunner,
        YouTubeGate youTube,
        IApplicationPaths applicationPaths,
        TimeProvider timeProvider,
        ILogger<TrailerStreams> logger)
        : this(
            tools,
            captionLanguages,
            processRunner,
            youTube,
            Path.Combine(applicationPaths.CachePath, "portfolio-trailers"),
            // The nightly downloads' work folder, whose cache of YouTube's scripts this shares.
            Path.Combine(applicationPaths.TempDirectory, "portfolio-trailers"),
            MostKept,
            timeProvider,
            logger)
    {
    }

    internal TrailerStreams(
        ITrailerTools tools,
        ICaptionLanguages captionLanguages,
        IProcessRunner processRunner,
        YouTubeGate youTube,
        string cacheFolder,
        string workFolder,
        long mostKept,
        TimeProvider timeProvider,
        ILogger<TrailerStreams> logger)
    {
        _tools = tools;
        _captionLanguages = captionLanguages;
        _processRunner = processRunner;
        _youTube = youTube;
        _cacheFolder = cacheFolder;
        _workFolder = workFolder;
        _mostKept = mostKept;
        _timeProvider = timeProvider;
        _logger = logger;
    }

    /// <summary>Whether <paramref name="videoId"/> is a YouTube video's ID, as the app sends it from Seerr's details.</summary>
    /// <param name="videoId">What the app sent.</param>
    /// <returns>Whether it is.</returns>
    public static bool IsVideoId(string videoId) => VideoId().IsMatch(videoId);

    /// <summary>
    /// Starts streaming trailer <paramref name="videoId"/> if it isn't kept or streaming already, and says where
    /// it has got to.
    /// </summary>
    /// <param name="videoId">The trailer, a YouTube video's ID (<see cref="IsVideoId"/>).</param>
    /// <returns>Where it has got to.</returns>
    public TrailerStreamStatus Start(string videoId)
    {
        if (!IsVideoId(videoId))
        {
            throw new ArgumentException($"{videoId} isn't a YouTube video's ID", nameof(videoId));
        }

        lock (_lock)
        {
            if (Status(videoId) is { } status)
            {
                return status;
            }

            if (_streaming.Count >= MostAtOnce)
            {
                return new TrailerStreamStatus(TrailerStreamState.Busy);
            }

            switch (_youTube.LookUpOnRequest())
            {
                case YouTubeAnswer.Blocked:
                    return new TrailerStreamStatus(TrailerStreamState.Blocked);
                case YouTubeAnswer.Busy:
                    return new TrailerStreamStatus(TrailerStreamState.Busy);
            }

            var streaming = new Streaming(Path.Combine(_cacheFolder, videoId));
            _streaming[videoId] = streaming;
            streaming.Run = Task.Run(() => StreamAsync(videoId, streaming));
            return new TrailerStreamStatus(TrailerStreamState.Preparing);
        }
    }

    /// <summary>
    /// Starts streaming trailer <paramref name="videoId"/> if it isn't already, and waits until the player can
    /// start on it, or it can't be streamed.
    /// </summary>
    /// <param name="videoId">The trailer, a YouTube video's ID (<see cref="IsVideoId"/>).</param>
    /// <param name="timeout">How long to wait.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>Where it has got to: still preparing only once <paramref name="timeout"/> has passed.</returns>
    public async Task<TrailerStreamStatus> WaitUntilPlayableAsync(string videoId, TimeSpan timeout, CancellationToken cancellationToken)
    {
        var status = Start(videoId);
        var waited = System.Diagnostics.Stopwatch.StartNew();
        while (status.State == TrailerStreamState.Preparing && waited.Elapsed < timeout)
        {
            await Task.Delay(TimeSpan.FromMilliseconds(100), cancellationToken).ConfigureAwait(false);
            lock (_lock)
            {
                // Gone from those streaming without a word: ended between the two looks.
                status = Status(videoId) ?? new TrailerStreamStatus(TrailerStreamState.Failed);
            }
        }

        return status;
    }

    /// <summary>
    /// Trailer <paramref name="videoId"/>'s playlist for the player (<see cref="TrailerStreamPlan.ForPlayer"/>),
    /// noting that it was asked for, so it's kept.
    /// </summary>
    /// <param name="videoId">The trailer.</param>
    /// <param name="query">The query the playlist was asked for with.</param>
    /// <returns>The playlist, else null where the player can't start on it.</returns>
    public string? Playlist(string videoId, string query)
    {
        if (!IsVideoId(videoId))
        {
            return null;
        }

        var folder = Path.Combine(_cacheFolder, videoId);
        var playlist = Read(Path.Combine(folder, TrailerStreamPlan.PlaylistName));
        if (playlist is null || !TrailerStreamPlan.IsPlayable(playlist))
        {
            return null;
        }

        Touch(Path.Combine(folder, CompleteName));
        return TrailerStreamPlan.ForPlayer(playlist, query);
    }

    /// <summary>Where trailer <paramref name="videoId"/>'s file <paramref name="name"/> is, for the player.</summary>
    /// <param name="videoId">The trailer.</param>
    /// <param name="name">The file: its init segment, or a segment.</param>
    /// <returns>The file, else null where it isn't one, or isn't there.</returns>
    public string? StreamFile(string videoId, string name)
    {
        if (!IsVideoId(videoId) || !TrailerStreamPlan.IsStreamFile(name))
        {
            return null;
        }

        var path = Path.Combine(_cacheFolder, videoId, name);
        return File.Exists(path) ? path : null;
    }

    /// <summary>
    /// Trailer <paramref name="videoId"/>'s captions in <paramref name="language"/>, as SRT, fetched from YouTube once
    /// its lookup is done (the trailer streaming, or kept), and kept with it: one someone uploaded in the language,
    /// else YouTube's own, made by speech recognition or translated by machine (<see cref="Captions.Choose"/>).
    /// </summary>
    /// <param name="videoId">The trailer.</param>
    /// <param name="language">The language, as the server names it, such as <c>spa</c>.</param>
    /// <param name="cancellationToken">Stops waiting, not the fetching, which others may be waiting on.</param>
    /// <returns>The file, else null where YouTube has none in the language, or they couldn't be fetched.</returns>
    public async Task<string?> CaptionsAsync(string videoId, string language, CancellationToken cancellationToken)
    {
        if (!IsVideoId(videoId) || Captions.Language(_captionLanguages, language) is not { } caption)
        {
            return null;
        }

        var folder = Path.Combine(_cacheFolder, videoId);
        var file = Captions.FileOf(folder, YtDlp.TrailerName, caption.Code);
        if (File.Exists(file))
        {
            return file;
        }

        Task<string?> fetching;
        lock (_lock)
        {
            var key = $"{videoId}/{caption.Code}";
            if (!_captions.TryGetValue(key, out var running))
            {
                _streaming.TryGetValue(videoId, out var streaming);
                running = Task.Run(() => FetchCaptionsAsync(videoId, caption, folder, file, streaming));
                _captions[key] = running;
                running.ContinueWith(
                    _ =>
                    {
                        lock (_lock)
                        {
                            _captions.Remove(key);
                        }
                    },
                    CancellationToken.None,
                    TaskContinuationOptions.None,
                    TaskScheduler.Default);
            }

            fetching = running;
        }

        return await fetching.WaitAsync(cancellationToken).ConfigureAwait(false);
    }

    /// <inheritdoc />
    public void Dispose() => _stopping.Cancel();

    /// <summary>Every trailer's streaming, for tests to wait on before deleting the cache.</summary>
    /// <returns>A task that's done once none is streaming.</returns>
    internal Task AllStreaming()
    {
        lock (_lock)
        {
            return Task.WhenAll(_streaming.Values.Select(streaming => streaming.Run ?? Task.CompletedTask).ToList());
        }
    }

    /// <summary>Trailer <paramref name="videoId"/>'s streaming, which ends once it's all there or has failed, for tests.</summary>
    /// <param name="videoId">The trailer.</param>
    /// <returns>Its streaming, else a task that's done where it isn't streaming.</returns>
    internal Task StreamingTask(string videoId)
    {
        lock (_lock)
        {
            return _streaming.TryGetValue(videoId, out var streaming) && streaming.Run is { } run ? run : Task.CompletedTask;
        }
    }

    /// <summary>Where <paramref name="videoId"/> has got to, else null where it's neither kept, streaming nor refused lately.</summary>
    private TrailerStreamStatus? Status(string videoId)
    {
        var folder = Path.Combine(_cacheFolder, videoId);
        if (_streaming.TryGetValue(videoId, out var streaming))
        {
            var playlist = Read(Path.Combine(folder, TrailerStreamPlan.PlaylistName));
            return new TrailerStreamStatus(
                playlist is not null && TrailerStreamPlan.IsPlayable(playlist) ? TrailerStreamState.Ready : TrailerStreamState.Preparing,
                streaming.Duration?.TotalSeconds);
        }

        if (Read(Path.Combine(folder, CompleteName)) is { } complete)
        {
            Touch(Path.Combine(folder, CompleteName));
            return new TrailerStreamStatus(
                TrailerStreamState.Ready,
                double.TryParse(complete, NumberStyles.Float, CultureInfo.InvariantCulture, out var seconds) ? seconds : null);
        }

        if (_refused.TryGetValue(videoId, out var refused))
        {
            if (refused.Until > _timeProvider.GetUtcNow())
            {
                return new TrailerStreamStatus(refused.State);
            }

            _refused.Remove(videoId);
        }

        return null;
    }

    private async Task StreamAsync(string videoId, Streaming streaming)
    {
        var token = _stopping.Token;
        var refusal = TrailerStreamState.Failed;
        try
        {
            CleanUp();
            if (await _tools.GetAsync(TrailerTools.OnRequestMaxAge, token).ConfigureAwait(false) is not { Ffmpeg: { } ffmpeg } tools)
            {
                _logger.LogError("Trailers can't be streamed without yt-dlp, Deno and the server's ffmpeg");
                return;
            }

            ProcessResult lookup;
            await _lookups.WaitAsync(token).ConfigureAwait(false);
            try
            {
                lookup = await _processRunner.RunAsync(tools.YtDlp, YtDlp.LookupArguments(videoId, _workFolder, tools.Deno), LookupTimeout, token).ConfigureAwait(false);
            }
            finally
            {
                _lookups.Release();
            }

            if (lookup.ExitCode != 0)
            {
                var failure = YtDlp.Classify(lookup.Error);
                _logger.LogWarning("Couldn't look up trailer {VideoId} on YouTube: {Error}", videoId, YtDlp.Errors(lookup.Error));
                switch (failure)
                {
                    case DownloadFailure.Blocked:
                        _youTube.Blocked();
                        refusal = TrailerStreamState.Blocked;
                        break;
                    case DownloadFailure.Unavailable:
                        refusal = TrailerStreamState.Unavailable;
                        break;
                }

                return;
            }

            if (TrailerStreamPlan.Parse(lookup.Output) is not { } plan)
            {
                _logger.LogWarning("yt-dlp found nothing of trailer {VideoId} that ffmpeg can read", videoId);
                return;
            }

            if (plan.Duration > LongestTrailer)
            {
                _logger.LogInformation("{VideoId} is too long to be a trailer", videoId);
                refusal = TrailerStreamState.Unavailable;
                return;
            }

            streaming.Duration = plan.Duration;
            // Read from YouTube's servers at a few points first, so bars burned into the picture can be cropped.
            var crop = plan.Duration is { } length
                ? await BlackBars.FindAsync(
                    _processRunner,
                    ffmpeg,
                    plan.Video.Url,
                    BlackBars.Points(TimeSpan.Zero, length, BlackBars.StreamPoints),
                    plan.Video.Width,
                    plan.Video.Height,
                    BlackBars.StreamTimeout,
                    token,
                    inputOptions: TrailerStreamPlan.InputOptions(plan.Video)).ConfigureAwait(false)
                : null;
            Delete(streaming.Folder);
            Directory.CreateDirectory(streaming.Folder);
            await File.WriteAllTextAsync(Path.Combine(streaming.Folder, InfoName), lookup.Output, token).ConfigureAwait(false);
            streaming.LookedUp.TrySetResult();
            var result = await _processRunner.RunAsync(ffmpeg, plan.FfmpegArguments(streaming.Folder, crop), LongestTrailer, token).ConfigureAwait(false);
            var playlist = Read(Path.Combine(streaming.Folder, TrailerStreamPlan.PlaylistName));
            if (result.ExitCode != 0 || playlist is null || !TrailerStreamPlan.IsComplete(playlist))
            {
                _logger.LogWarning("Couldn't stream trailer {VideoId}: {Error}", videoId, result.Error.Trim());
                return;
            }

            await File.WriteAllTextAsync(
                Path.Combine(streaming.Folder, CompleteName),
                plan.Duration?.TotalSeconds.ToString(CultureInfo.InvariantCulture) ?? string.Empty,
                token).ConfigureAwait(false);
            Touch(Path.Combine(streaming.Folder, CompleteName));
            refusal = TrailerStreamState.Ready;
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested)
        {
            // The server is stopping.
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or InvalidOperationException or System.ComponentModel.Win32Exception)
        {
            _logger.LogError(exception, "Couldn't stream trailer {VideoId}", videoId);
        }
        finally
        {
            streaming.LookedUp.TrySetResult();
            lock (_lock)
            {
                if (refusal != TrailerStreamState.Ready)
                {
                    Delete(streaming.Folder);
                    _refused[videoId] = (refusal, _timeProvider.GetUtcNow() + refusal switch
                    {
                        TrailerStreamState.Unavailable => UnavailableFor,
                        TrailerStreamState.Blocked => YouTubeGate.BlockedFor,
                        _ => FailedFor,
                    });
                }

                _streaming.Remove(videoId);
            }
        }
    }

    /// <summary>
    /// Deletes what's in the cache and not streaming: what was left half done, trailers not asked for in
    /// <see cref="KeptFor"/>, then those asked for longest ago while they take more than <see cref="MostKept"/>.
    /// </summary>
    private void CleanUp()
    {
        DirectoryInfo[] folders;
        HashSet<string> streaming;
        lock (_lock)
        {
            streaming = _streaming.Values.Select(value => value.Folder).ToHashSet(StringComparer.Ordinal);
            folders = Directory.Exists(_cacheFolder) ? new DirectoryInfo(_cacheFolder).GetDirectories() : [];
        }

        var kept = new List<(DirectoryInfo Folder, DateTimeOffset LastAsked, long Size)>();
        var now = _timeProvider.GetUtcNow();
        foreach (var folder in folders.Where(folder => !streaming.Contains(folder.FullName)))
        {
            var complete = new FileInfo(Path.Combine(folder.FullName, CompleteName));
            if (!complete.Exists || now - complete.LastWriteTimeUtc >= KeptFor)
            {
                Delete(folder.FullName);
                continue;
            }

            kept.Add((folder, complete.LastWriteTimeUtc, folder.EnumerateFiles().Sum(file => file.Length)));
        }

        var size = kept.Sum(trailer => trailer.Size);
        foreach (var trailer in kept.OrderBy(trailer => trailer.LastAsked))
        {
            if (size <= _mostKept)
            {
                break;
            }

            Delete(trailer.Folder.FullName);
            size -= trailer.Size;
        }
    }

    private static string? Read(string path)
    {
        try
        {
            return File.ReadAllText(path);
        }
        catch (Exception exception) when (exception is FileNotFoundException or DirectoryNotFoundException or IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    private void Touch(string path)
    {
        try
        {
            if (File.Exists(path))
            {
                File.SetLastWriteTimeUtc(path, _timeProvider.GetUtcNow().UtcDateTime);
            }
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            // Kept as long as it would have been.
        }
    }

    private void Delete(string folder)
    {
        try
        {
            if (Directory.Exists(folder))
            {
                Directory.Delete(folder, recursive: true);
            }
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            _logger.LogWarning(exception, "Couldn't delete {Folder}", folder);
        }
    }

    [GeneratedRegex("^[A-Za-z0-9_-]{11}$")]
    private static partial Regex VideoId();

    private async Task<string?> FetchCaptionsAsync(string videoId, CaptionLanguage caption, string folder, string file, Streaming? streaming)
    {
        var token = _stopping.Token;
        var none = Path.Combine(folder, $"{YtDlp.TrailerName}.{caption.Code}.none");
        var work = Path.Combine(_workFolder, "captions", $"{videoId}-{caption.Code}");
        try
        {
            if (streaming is not null)
            {
                await streaming.LookedUp.Task.WaitAsync(LookupTimeout, token).ConfigureAwait(false);
            }

            if (File.Exists(none) || Read(Path.Combine(folder, InfoName)) is not { } info)
            {
                return null;
            }

            if (await _tools.GetAsync(TrailerTools.OnRequestMaxAge, token).ConfigureAwait(false) is not { } tools)
            {
                return null;
            }

            if (!Captions.Choose(info, [caption]).TryGetValue(caption.Code, out var key))
            {
                await File.WriteAllTextAsync(none, string.Empty, token).ConfigureAwait(false);
                return null;
            }

            // YouTube's links last some hours, and a trailer is kept for days.
            if (Captions.Expiry(info, [key]) is { } expiry && expiry - _timeProvider.GetUtcNow() < CaptionLinksMargin)
            {
                if (await LookUpAgainAsync(videoId, folder, tools, token).ConfigureAwait(false) is not { } fresh)
                {
                    return null;
                }

                info = fresh;
                if (!Captions.Choose(info, [caption]).TryGetValue(caption.Code, out key))
                {
                    await File.WriteAllTextAsync(none, string.Empty, token).ConfigureAwait(false);
                    return null;
                }
            }

            await _captionFetches.WaitAsync(token).ConfigureAwait(false);
            try
            {
                Delete(work);
                Directory.CreateDirectory(work);
                var infoFile = Path.Combine(work, InfoName);
                await File.WriteAllTextAsync(infoFile, info, token).ConfigureAwait(false);
                var result = await _processRunner.RunAsync(tools.YtDlp, YtDlp.CaptionArguments(infoFile, [key], work, _workFolder, tools.Deno, 0), CaptionsTimeout, token).ConfigureAwait(false);
                if (Read(YtDlp.CaptionFile(work, key)) is not { } json)
                {
                    _logger.LogInformation("Couldn't fetch trailer {VideoId}'s captions in {Language}: {Error}", videoId, caption.Code, YtDlp.Errors(result.Error));
                    if (result.ExitCode != 0 && YtDlp.Classify(result.Error) == DownloadFailure.Blocked)
                    {
                        _youTube.Blocked();
                    }

                    return null;
                }

                if (!Directory.Exists(folder))
                {
                    // Deleted meanwhile, as the cache was cleaned up.
                    return null;
                }

                if (Captions.ToSrt(json) is not { } srt)
                {
                    await File.WriteAllTextAsync(none, string.Empty, token).ConfigureAwait(false);
                    return null;
                }

                await File.WriteAllTextAsync(file + ".partial", srt, token).ConfigureAwait(false);
                File.Move(file + ".partial", file, overwrite: true);
                return file;
            }
            finally
            {
                _captionFetches.Release();
                Delete(work);
            }
        }
        catch (OperationCanceledException) when (token.IsCancellationRequested)
        {
            return null;
        }
        catch (TimeoutException)
        {
            return null;
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException or InvalidOperationException or System.ComponentModel.Win32Exception)
        {
            _logger.LogWarning(exception, "Couldn't fetch trailer {VideoId}'s captions in {Language}", videoId, caption.Code);
            return null;
        }
    }

    /// <summary>Looks trailer <paramref name="videoId"/> up again, as a lookup on request, for links to its captions that still work.</summary>
    /// <returns>What yt-dlp found, else null where it couldn't, or YouTube is turning the server away or has been asked enough lately.</returns>
    private async Task<string?> LookUpAgainAsync(string videoId, string folder, TrailerToolPaths tools, CancellationToken token)
    {
        if (_youTube.LookUpOnRequest() != YouTubeAnswer.Open)
        {
            return null;
        }

        ProcessResult lookup;
        await _lookups.WaitAsync(token).ConfigureAwait(false);
        try
        {
            lookup = await _processRunner.RunAsync(tools.YtDlp, YtDlp.LookupArguments(videoId, _workFolder, tools.Deno), LookupTimeout, token).ConfigureAwait(false);
        }
        finally
        {
            _lookups.Release();
        }

        if (lookup.ExitCode != 0)
        {
            if (YtDlp.Classify(lookup.Error) == DownloadFailure.Blocked)
            {
                _youTube.Blocked();
            }

            return null;
        }

        if (!Directory.Exists(folder))
        {
            return null;
        }

        await File.WriteAllTextAsync(Path.Combine(folder, InfoName), lookup.Output, token).ConfigureAwait(false);
        return lookup.Output;
    }

    private sealed class Streaming(string folder)
    {
        public string Folder { get; } = folder;

        /// <summary>Gets what's done once the trailer has been looked up, and what was found kept, or it ended without.</summary>
        public TaskCompletionSource LookedUp { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);

        public TimeSpan? Duration { get; set; }

        public Task? Run { get; set; }
    }
}
