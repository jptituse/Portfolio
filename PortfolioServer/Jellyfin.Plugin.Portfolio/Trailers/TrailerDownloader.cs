using System.Globalization;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>What a run of the trailers needs.</summary>
/// <param name="Movies">Whether movies get trailers.</param>
/// <param name="Shows">Whether shows get trailers.</param>
/// <param name="MakesClips">Whether an item with no trailer to download gets a clip of itself.</param>
/// <param name="YtDlpPath">The yt-dlp to download them with.</param>
/// <param name="DenoPath">The Deno yt-dlp runs YouTube's scripts with.</param>
/// <param name="FfmpegPath">The server's ffmpeg, else null.</param>
/// <param name="ToneMapping">How the server tone-maps HDR, else null where its ffmpeg can't in software.</param>
/// <param name="WorkFolder">Where yt-dlp and ffmpeg keep what they're still working on.</param>
/// <param name="HistoryPath">The file of what became of each item's trailer and clip.</param>
/// <param name="FfprobePath">The server's ffprobe, which says a downloaded trailer's codec, else null,
/// when nothing is converted (<see cref="TrailerConversion"/>).</param>
/// <param name="CaptionLanguages">The languages to fetch each downloaded trailer's captions in (<see
/// cref="Captions.Wanted"/>), else none.</param>
public sealed record TrailerRun(
    bool Movies,
    bool Shows,
    bool MakesClips,
    string YtDlpPath,
    string DenoPath,
    string? FfmpegPath,
    ToneMapping? ToneMapping,
    string WorkFolder,
    string HistoryPath,
    string? FfprobePath = null,
    IReadOnlyList<CaptionLanguage>? CaptionLanguages = null);

/// <summary>What a run did.</summary>
/// <param name="Downloaded">How many trailers it downloaded.</param>
/// <param name="Clipped">How many clips it made.</param>
/// <param name="Unavailable">How many trailers YouTube won't give.</param>
/// <param name="Failed">How many trailers and clips failed: trailers to try again next run, clips once their file changes.</param>
/// <param name="WasBlocked">Whether YouTube turned the server away, which ended the run's downloads.</param>
/// <param name="Converted">How many downloaded trailers it made H.264.</param>
/// <param name="Captioned">How many downloaded trailers it fetched captions for.</param>
public sealed record TrailerRunSummary(int Downloaded, int Clipped, int Unavailable, int Failed, bool WasBlocked, int Converted = 0, int Captioned = 0);

/// <summary>
/// Downloads the trailers of movies and shows that have none of their own into a <c>trailers</c> folder in
/// each one's folder, where the server finds them as local trailers, so apps play them as any file. One
/// with no trailer on YouTube, or one YouTube won't give, gets a clip of itself instead (<see cref="Clips"/>),
/// until a trailer comes. A trailer downloaded in another codec than H.264 is made H.264 (<see
/// cref="TrailerConversion"/>), as it's downloaded, and those downloaded before once a run can.
/// </summary>
public class TrailerDownloader
{
    /// <summary>How long one trailer may take before yt-dlp is stopped.</summary>
    internal static readonly TimeSpan DownloadTimeout = TimeSpan.FromMinutes(15);

    /// <summary>How long looking up a trailer's captions, or fetching them, may take, mine.</summary>
    internal static readonly TimeSpan CaptionsTimeout = TimeSpan.FromMinutes(3);

    /// <summary>
    /// The most trailers downloaded before whose captions a run looks up on YouTube, each asking it as a
    /// download does, so a library's worth of trailers downloaded before captions came in, or a user's new
    /// language, is caught up over a few nights, mine.
    /// </summary>
    internal const int MostCaptionLookups = 50;

    /// <summary>How long yt-dlp pauses before fetching each caption, in seconds, mine.</summary>
    internal const int CaptionPause = 2;

    private static readonly HashSet<string> _videoExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".mp4", ".m4v", ".mkv", ".webm", ".mov", ".avi", ".ts", ".wmv",
    };

    private readonly ITrailerLibrary _library;
    private readonly IProcessRunner _processRunner;
    private readonly YouTubeGate _youTube;
    private readonly TimeProvider _timeProvider;
    private readonly ILogger<TrailerDownloader> _logger;

    /// <summary>Initializes a new instance of the <see cref="TrailerDownloader"/> class.</summary>
    /// <param name="library">The server's library.</param>
    /// <param name="processRunner">What runs yt-dlp and ffmpeg.</param>
    /// <param name="youTube">Whether YouTube is turning the server away, which trailers streamed on request share.</param>
    /// <param name="timeProvider">The time, for the history.</param>
    /// <param name="logger">Where it says what it did.</param>
    public TrailerDownloader(ITrailerLibrary library, IProcessRunner processRunner, YouTubeGate youTube, TimeProvider timeProvider, ILogger<TrailerDownloader> logger)
    {
        _library = library;
        _processRunner = processRunner;
        _youTube = youTube;
        _timeProvider = timeProvider;
        _logger = logger;
    }

    /// <summary>
    /// Downloads a trailer for each movie and show that has none of its own, else makes a clip of it, one at
    /// a time, skipping what's been done before, and stopping if YouTube turns the server away; then makes
    /// H.264 of the trailers downloaded before that aren't yet.
    /// </summary>
    /// <param name="run">What the run needs.</param>
    /// <param name="progress">How far through the items it is, out of 100.</param>
    /// <param name="cancellationToken">Stops it, after the item it's on.</param>
    /// <returns>What it did.</returns>
    public async Task<TrailerRunSummary> RunAsync(TrailerRun run, IProgress<double> progress, CancellationToken cancellationToken)
    {
        var candidates = _library.ItemsWithoutTrailers(run.Movies, run.Shows);
        var libraryFolders = _library.LibraryFolders().Select(Normalized).ToHashSet(StringComparer.OrdinalIgnoreCase);
        var history = TrailerHistory.Load(run.HistoryPath);
        // Downloaded before, as it came, such as before the server converted them; neither asks YouTube.
        IReadOnlyList<Guid> earlier = run.FfprobePath is not null && run.FfmpegPath is not null ? history.DownloadsToConvert() : [];
        var total = Math.Max(1, candidates.Count + earlier.Count);
        int downloaded = 0, clipped = 0, unavailable = 0, failed = 0, converted = 0, captioned = 0;
        var captionLanguages = run.CaptionLanguages ?? [];
        // Downloaded this run, whose captions were asked for as they were, so the pass over those before skips them.
        var downloadedNow = new HashSet<Guid>();
        var blocked = false;
        for (var index = 0; index < candidates.Count; index++)
        {
            cancellationToken.ThrowIfCancellationRequested();
            progress.Report(100.0 * index / total);
            var item = candidates[index];

            // Never in a library's own folder, where every item would take it as its own.
            if (libraryFolders.Contains(Normalized(item.Folder)) || !Directory.Exists(item.Folder))
            {
                _logger.LogDebug("{Item} isn't in a folder of its own, so it gets no trailer", item.Name);
                continue;
            }

            var trailersFolder = Path.Combine(item.Folder, "trailers");
            var trailer = TrailerChoice.Best(item.RemoteTrailers);
            if (trailer is not null && !history.IsSettled(item.Id, trailer.Url))
            {
                if (HasVideo(trailersFolder))
                {
                    // Put there by someone else since the server last looked.
                    _library.Refresh(item.Id);
                    history.Record(item.Id, trailer.Url, TrailerOutcome.Found, _timeProvider.GetUtcNow());
                    continue;
                }

                // Turned away lately, here or by a trailer streamed on request.
                if (_youTube.IsBlocked)
                {
                    _logger.LogWarning("YouTube turned the server away lately, so trailers wait until the next run");
                    blocked = true;
                    break;
                }

                switch (await DownloadAsync(item, trailer, trailersFolder, run, cancellationToken).ConfigureAwait(false))
                {
                    case null:
                        downloaded++;
                        history.Record(item.Id, trailer.Url, TrailerOutcome.Downloaded, _timeProvider.GetUtcNow());
                        RemoveClip(item, history);
                        downloadedNow.Add(item.Id);
                        switch (await CaptionsAfterDownloadAsync(item, run, history, cancellationToken).ConfigureAwait(false))
                        {
                            case CaptionsOutcome.Fetched:
                                captioned++;
                                break;
                            case CaptionsOutcome.Blocked:
                                blocked = true;
                                break;
                        }

                        // Before the server first looks at it, so it never lists it as it came.
                        switch (await ConvertAsync(item.Id, item.Name, item.Folder, run, history, cancellationToken).ConfigureAwait(false))
                        {
                            case true:
                                converted++;
                                break;
                            case false:
                                failed++;
                                break;
                        }

                        _library.Refresh(item.Id);
                        if (blocked)
                        {
                            break;
                        }

                        continue;
                    case DownloadFailure.Unavailable:
                        unavailable++;
                        history.Record(item.Id, trailer.Url, TrailerOutcome.Unavailable, _timeProvider.GetUtcNow());
                        break;
                    case DownloadFailure.Blocked:
                        _youTube.Blocked();
                        _logger.LogWarning("YouTube is turning the server away, so trailers wait until the next run");
                        blocked = true;
                        break;
                    case DownloadFailure.Failed:
                        // Not a clip yet: the trailer may download next run.
                        failed++;
                        continue;
                }

                if (blocked)
                {
                    break;
                }
            }
            else if (trailer is not null && history.OutcomeOf(item.Id) is not TrailerOutcome.Unavailable)
            {
                // Downloaded or found before, and perhaps deleted since.
                continue;
            }

            // No trailer on YouTube, or one YouTube won't give.
            if (run.MakesClips && run.FfmpegPath is { } ffmpeg && !HasVideo(trailersFolder))
            {
                switch (await ClipAsync(item, ffmpeg, run, history, cancellationToken).ConfigureAwait(false))
                {
                    case true:
                        clipped++;
                        _library.Refresh(item.Id);
                        break;
                    case false:
                        failed++;
                        break;
                }
            }
        }

        for (var index = 0; index < earlier.Count; index++)
        {
            cancellationToken.ThrowIfCancellationRequested();
            progress.Report(100.0 * (candidates.Count + index) / total);
            var itemId = earlier[index];
            // Unless the run has settled it since.
            if (history.OutcomeOf(itemId) is not TrailerOutcome.Downloaded
                || history.ConversionOf(itemId) is not null
                || _library.FolderOf(itemId) is not { } folder)
            {
                continue;
            }

            switch (await ConvertAsync(itemId, Path.GetFileName(folder), folder, run, history, cancellationToken).ConfigureAwait(false))
            {
                case true:
                    converted++;
                    _library.Refresh(itemId);
                    break;
                case false:
                    failed++;
                    break;
            }
        }

        if (!blocked && captionLanguages.Count > 0)
        {
            (captioned, blocked) = await CaptionEarlierDownloadsAsync(captioned, run, captionLanguages, downloadedNow, history, cancellationToken).ConfigureAwait(false);
        }

        progress.Report(100);
        return new TrailerRunSummary(downloaded, clipped, unavailable, failed, blocked, converted, captioned);
    }

    /// <summary>
    /// Fetches the captions of trailers downloaded before, in the languages they weren't asked for in, looking
    /// each up on YouTube again, at most <see cref="MostCaptionLookups"/> a run.
    /// </summary>
    /// <returns>How many trailers have had captions fetched, and whether YouTube turned the server away.</returns>
    private async Task<(int Captioned, bool Blocked)> CaptionEarlierDownloadsAsync(
        int captioned,
        TrailerRun run,
        IReadOnlyList<CaptionLanguage> languages,
        HashSet<Guid> downloadedNow,
        TrailerHistory history,
        CancellationToken cancellationToken)
    {
        var lookups = 0;
        foreach (var (itemId, url) in history.DownloadsWantingCaptions(languages.Select(language => language.Code).ToList()))
        {
            if (downloadedNow.Contains(itemId))
            {
                continue;
            }

            cancellationToken.ThrowIfCancellationRequested();
            if (lookups >= MostCaptionLookups)
            {
                break;
            }

            if (_library.FolderOf(itemId) is not { } folder || DownloadedTrailer(folder) is not { } trailer)
            {
                continue;
            }

            if (_youTube.IsBlocked)
            {
                return (captioned, true);
            }

            lookups++;
            var asked = history.CaptionsOf(itemId) ?? [];
            var missing = languages.Where(language => !asked.Contains(language.Code, StringComparer.Ordinal)).ToList();
            var lookup = await _processRunner.RunAsync(run.YtDlpPath, YtDlp.CaptionLookupArguments(url, run.WorkFolder, run.DenoPath), CaptionsTimeout, cancellationToken).ConfigureAwait(false);
            if (lookup.ExitCode != 0)
            {
                switch (YtDlp.Classify(lookup.Error))
                {
                    case DownloadFailure.Blocked:
                        _youTube.Blocked();
                        _logger.LogWarning("YouTube is turning the server away, so captions wait until the next run");
                        return (captioned, true);
                    case DownloadFailure.Unavailable:
                        // Gone from YouTube since, so there's nothing more to ask for.
                        history.RecordCaptions(itemId, missing.Select(language => language.Code));
                        break;
                    default:
                        _logger.LogInformation("Couldn't look up the captions of {Url}: {Error}", url, YtDlp.Errors(lookup.Error));
                        break;
                }

                continue;
            }

            switch (await FetchCaptionsAsync(itemId, trailer, lookup.Output, missing, run, history, cancellationToken).ConfigureAwait(false))
            {
                case CaptionsOutcome.Fetched:
                    captioned++;
                    _library.Refresh(itemId);
                    break;
                case CaptionsOutcome.Blocked:
                    return (captioned, true);
            }
        }

        return (captioned, false);
    }

    /// <summary>Fetches the captions of a trailer just downloaded, from what yt-dlp found of it as it did.</summary>
    private async Task<CaptionsOutcome> CaptionsAfterDownloadAsync(TrailerCandidate item, TrailerRun run, TrailerHistory history, CancellationToken cancellationToken)
    {
        var infoFile = YtDlp.InfoFile(run.WorkFolder, InfoName(item.Id));
        try
        {
            if (run.CaptionLanguages is not { Count: > 0 } languages || DownloadedTrailer(item.Folder) is not { } trailer)
            {
                return CaptionsOutcome.None;
            }

            if (ReadText(infoFile) is not { } info)
            {
                // Without it, the trailer's captions wait for the pass over those downloaded before.
                return CaptionsOutcome.None;
            }

            return await FetchCaptionsAsync(item.Id, trailer, info, languages, run, history, cancellationToken).ConfigureAwait(false);
        }
        finally
        {
            TryDeleteFile(infoFile);
        }
    }

    /// <summary>
    /// Fetches a downloaded trailer's captions in <paramref name="languages"/>, as SRT beside it, which the server
    /// reads as its subtitles (<c>Trailer.spa.srt</c>), and notes them in its history with the languages YouTube
    /// has none in, so they aren't asked for again; one that failed is asked for again next run.
    /// </summary>
    private async Task<CaptionsOutcome> FetchCaptionsAsync(
        Guid itemId,
        string trailer,
        string info,
        IReadOnlyList<CaptionLanguage> languages,
        TrailerRun run,
        TrailerHistory history,
        CancellationToken cancellationToken)
    {
        var chosen = Captions.Choose(info, languages);
        var settled = languages.Where(language => !chosen.ContainsKey(language.Code)).Select(language => language.Code).ToList();
        var fetched = 0;
        var outcome = CaptionsOutcome.None;
        if (chosen.Count > 0)
        {
            var work = Path.Combine(run.WorkFolder, "captions");
            TryDelete(work);
            try
            {
                Directory.CreateDirectory(work);
                var infoFile = Path.Combine(work, "video.info.json");
                await File.WriteAllTextAsync(infoFile, info, cancellationToken).ConfigureAwait(false);
                var arguments = YtDlp.CaptionArguments(infoFile, chosen.Values.Distinct(StringComparer.Ordinal), work, run.WorkFolder, run.DenoPath, CaptionPause);
                var result = await _processRunner.RunAsync(run.YtDlpPath, arguments, CaptionsTimeout, cancellationToken).ConfigureAwait(false);
                var folder = Path.GetDirectoryName(trailer)!;
                var name = Path.GetFileNameWithoutExtension(trailer);
                foreach (var (code, key) in chosen)
                {
                    if (ReadText(YtDlp.CaptionFile(work, key)) is not { } json)
                    {
                        continue;
                    }

                    settled.Add(code);
                    if (Captions.ToSrt(json) is { } srt)
                    {
                        await WriteAtomicallyAsync(Captions.FileOf(folder, name, code), srt, cancellationToken).ConfigureAwait(false);
                        fetched++;
                    }
                }

                if (settled.Count < languages.Count && result.ExitCode != 0)
                {
                    _logger.LogInformation("Couldn't fetch all of {Trailer}'s captions: {Error}", trailer, YtDlp.Errors(result.Error));
                    if (YtDlp.Classify(result.Error) == DownloadFailure.Blocked)
                    {
                        _youTube.Blocked();
                        outcome = CaptionsOutcome.Blocked;
                    }
                }
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
            {
                _logger.LogWarning(exception, "Couldn't keep {Trailer}'s captions", trailer);
            }
            finally
            {
                TryDelete(work);
            }
        }

        history.RecordCaptions(itemId, settled);
        return outcome == CaptionsOutcome.Blocked ? outcome : fetched > 0 ? CaptionsOutcome.Fetched : CaptionsOutcome.None;
    }

    private static string InfoName(Guid itemId) => itemId.ToString("N", System.Globalization.CultureInfo.InvariantCulture);

    private static string? ReadText(string path)
    {
        try
        {
            return File.Exists(path) ? File.ReadAllText(path) : null;
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    private static async Task WriteAtomicallyAsync(string path, string contents, CancellationToken cancellationToken)
    {
        var temporary = path + ".partial";
        await File.WriteAllTextAsync(temporary, contents, cancellationToken).ConfigureAwait(false);
        File.Move(temporary, path, overwrite: true);
    }

    private void TryDeleteFile(string path)
    {
        try
        {
            File.Delete(path);
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            _logger.LogDebug(exception, "Couldn't delete {File}", path);
        }
    }

    /// <summary>
    /// Makes the trailer downloaded into the item's <c>trailers</c> folder H.264 where it isn't, in its place
    /// (<see cref="TrailerConversion"/>), noting what became of it, so it's looked at once.
    /// </summary>
    /// <returns>Whether it was made H.264, else null where nothing was to be done, or can't be yet.</returns>
    private async Task<bool?> ConvertAsync(Guid itemId, string name, string folder, TrailerRun run, TrailerHistory history, CancellationToken cancellationToken)
    {
        if (run.FfprobePath is not { } ffprobe || run.FfmpegPath is not { } ffmpeg || DownloadedTrailer(folder) is not { } trailer)
        {
            // Gone, such as deleted by someone: looked for again next run, which costs a folder's listing.
            return null;
        }

        var probed = await _processRunner.RunAsync(ffprobe, TrailerConversion.ProbeArguments(trailer), TrailerConversion.ProbeTimeout, cancellationToken).ConfigureAwait(false);
        if (probed.ExitCode != 0 || TrailerConversion.Probe(probed.Output) is not { } streams)
        {
            _logger.LogWarning("Couldn't read {Item}'s trailer {File}, so it's left as it came: {Error}", name, trailer, probed.Error.Trim());
            history.RecordConversion(itemId, TrailerConversionOutcome.Failed);
            return false;
        }

        var crop = streams.IsKeptAnyway
            ? null
            : await BlackBars.FindAsync(
                _processRunner,
                ffmpeg,
                trailer,
                BlackBars.Points(TimeSpan.Zero, streams.Duration ?? TimeSpan.Zero, BlackBars.FilePoints),
                streams.Width,
                streams.Height,
                BlackBars.Timeout,
                cancellationToken).ConfigureAwait(false);
        if (streams.IsKept(crop))
        {
            history.RecordConversion(itemId, TrailerConversionOutcome.Kept);
            return null;
        }

        Directory.CreateDirectory(run.WorkFolder);
        var temporary = Path.Combine(run.WorkFolder, $"trailer-{itemId:N}.mp4");
        var destination = Path.Combine(folder, "trailers", YtDlp.TrailerName + ".mp4");
        try
        {
            var result = await _processRunner.RunAsync(ffmpeg, TrailerConversion.Arguments(trailer, temporary, streams, crop), TrailerConversion.Timeout, cancellationToken).ConfigureAwait(false);
            if (result.ExitCode != 0 || !File.Exists(temporary) || new FileInfo(temporary).Length == 0)
            {
                _logger.LogWarning("Couldn't make H.264 of {Item}'s {Codec} trailer {File}, so it's left as it came: {Error}", name, streams.Video, trailer, result.Error.Trim());
                history.RecordConversion(itemId, TrailerConversionOutcome.Failed);
                return false;
            }

            File.Move(temporary, destination, overwrite: true);
            if (!string.Equals(trailer, destination, StringComparison.Ordinal))
            {
                File.Delete(trailer);
            }

            history.RecordConversion(itemId, TrailerConversionOutcome.Converted);
            _logger.LogInformation(
                "Made H.264 of {Item}'s {Codec} trailer at {File}, {Size}",
                name,
                streams.Video,
                destination,
                crop is null ? "as it came" : $"cropped to {crop.Width}x{crop.Height} between its black bars");
            return true;
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            // Such as a file the server is reading: tried again next run.
            _logger.LogWarning(exception, "Couldn't put {Item}'s H.264 trailer at {File}", name, destination);
            return false;
        }
        finally
        {
            File.Delete(temporary);
        }
    }

    /// <summary>The trailer downloaded into an item's <c>trailers</c> folder, by its name, else null.</summary>
    private static string? DownloadedTrailer(string folder)
    {
        var trailers = Path.Combine(folder, "trailers");
        return Directory.Exists(trailers)
            ? Directory.EnumerateFiles(trailers)
                .Where(file => _videoExtensions.Contains(Path.GetExtension(file))
                    && string.Equals(Path.GetFileNameWithoutExtension(file), YtDlp.TrailerName, StringComparison.Ordinal))
                .Order(StringComparer.Ordinal)
                .FirstOrDefault()
            : null;
    }

    /// <returns>Null once the trailer's in its folder, else why it isn't.</returns>
    private async Task<DownloadFailure?> DownloadAsync(TrailerCandidate item, RemoteTrailer trailer, string trailersFolder, TrailerRun run, CancellationToken cancellationToken)
    {
        var folderExisted = Directory.Exists(trailersFolder);
        var ffmpegFolder = run.FfmpegPath is null ? null : Path.GetDirectoryName(run.FfmpegPath);
        var infoName = run.CaptionLanguages is { Count: > 0 } ? InfoName(item.Id) : null;
        var arguments = YtDlp.Arguments(trailer.Url, trailersFolder, run.WorkFolder, run.DenoPath, ffmpegFolder, infoName);
        ProcessResult result;
        try
        {
            result = await _processRunner.RunAsync(run.YtDlpPath, arguments, DownloadTimeout, cancellationToken).ConfigureAwait(false);
        }
        finally
        {
            // What it left half done, stopped or not.
            TryDelete(Path.Combine(run.WorkFolder, "partial"));
        }

        if (result.ExitCode == 0 && YtDlp.DownloadedFile(result.Output) is { } file && File.Exists(file))
        {
            _logger.LogInformation("Downloaded {Item}'s trailer to {File}", item.Name, file);
            return null;
        }

        if (!folderExisted)
        {
            DeleteIfEmpty(trailersFolder);
        }

        if (infoName is not null)
        {
            TryDeleteFile(YtDlp.InfoFile(run.WorkFolder, infoName));
        }

        if (result.ExitCode == 0)
        {
            // It ended well with nothing to show for it, such as a trailer over the largest it takes.
            _logger.LogInformation("yt-dlp downloaded nothing for {Item}'s trailer {Url}", item.Name, trailer.Url);
            return DownloadFailure.Unavailable;
        }

        var failure = YtDlp.Classify(result.Error);
        _logger.LogInformation("Couldn't download {Item}'s trailer {Url} ({Failure}): {Error}", item.Name, trailer.Url, failure, YtDlp.Errors(result.Error));
        return failure;
    }

    /// <returns>Whether a clip was made, else null where none was tried.</returns>
    private async Task<bool?> ClipAsync(TrailerCandidate item, string ffmpeg, TrailerRun run, TrailerHistory history, CancellationToken cancellationToken)
    {
        var previous = history.ClipOf(item.Id);
        var destination = Path.Combine(item.Folder, Clips.FolderName, Clips.FileName);
        // Made before the plugin cropped black bars, and still there: made again without them, if it has any.
        var remakes = previous is { WasMade: true, LooksForBars: false } && previous.Path == destination && File.Exists(destination);
        if (previous is { WasMade: true } && !remakes)
        {
            // Made before, and perhaps deleted since.
            return null;
        }

        if (_library.ClipSourceOf(item.Id) is not { } source)
        {
            _logger.LogDebug("{Item} has no file to make a clip of", item.Name);
            return null;
        }

        if (!remakes && previous is not null && previous.Source == source.Path)
        {
            // ffmpeg couldn't, and the file's the same.
            return null;
        }

        if (Clips.Obstacle(source, run.ToneMapping) is { } obstacle)
        {
            _logger.LogInformation("{Item} gets no clip: {Reason}", item.Name, obstacle);
            return null;
        }

        if (!remakes && File.Exists(destination))
        {
            _logger.LogInformation("{Item} has a clip of someone else's at {Path}, so it's left as it is", item.Name, destination);
            return null;
        }

        var (start, length) = Clips.Span(source.Runtime)!.Value;
        var crop = await BlackBars.FindAsync(
            _processRunner,
            ffmpeg,
            source.Path,
            BlackBars.Points(start, length, BlackBars.FilePoints),
            source.Width,
            source.Height,
            BlackBars.Timeout,
            cancellationToken,
            source.VideoStream.ToString(CultureInfo.InvariantCulture)).ConfigureAwait(false);
        if (remakes && crop is null)
        {
            // It has none.
            history.RecordClip(item.Id, previous! with { LooksForBars = true });
            return null;
        }

        Directory.CreateDirectory(run.WorkFolder);
        var temporary = Path.Combine(run.WorkFolder, $"clip-{item.Id:N}.mp4");
        try
        {
            var result = await _processRunner.RunAsync(ffmpeg, Clips.Arguments(source, temporary, run.ToneMapping, crop), Clips.Timeout, cancellationToken).ConfigureAwait(false);
            if (result.ExitCode != 0 || !File.Exists(temporary) || new FileInfo(temporary).Length == 0)
            {
                _logger.LogWarning("Couldn't make a clip of {Item} from {Source}: {Error}", item.Name, source.Path, result.Error.Trim());
                // One made before stays as it is, bars and all.
                history.RecordClip(item.Id, remakes ? previous! with { LooksForBars = true } : new ClipRecord(source.Path, null, _timeProvider.GetUtcNow(), LooksForBars: true));
                return false;
            }

            Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
            File.Move(temporary, destination, overwrite: remakes);
            history.RecordClip(item.Id, new ClipRecord(source.Path, destination, _timeProvider.GetUtcNow(), LooksForBars: true));
            _logger.LogInformation(
                "Made a clip of {Item} at {Path}, {Size}",
                item.Name,
                destination,
                crop is null ? "as its source is" : $"cropped to {crop.Width}x{crop.Height} between its black bars");
            return true;
        }
        catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
        {
            // Such as a media folder the server can't write to: tried again next run.
            _logger.LogWarning(exception, "Couldn't put {Item}'s clip at {Path}", item.Name, destination);
            return false;
        }
        finally
        {
            File.Delete(temporary);
        }
    }

    /// <summary>Takes away the clip made of an item, now that it has a trailer.</summary>
    private void RemoveClip(TrailerCandidate item, TrailerHistory history)
    {
        if (history.ClipOf(item.Id) is { Path: { } path })
        {
            try
            {
                File.Delete(path);
                DeleteIfEmpty(Path.GetDirectoryName(path)!);
                _logger.LogInformation("Took away {Item}'s clip, now that it has a trailer", item.Name);
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
            {
                _logger.LogWarning(exception, "Couldn't take away {Item}'s clip at {Path}", item.Name, path);
            }
        }

        history.ForgetClip(item.Id);
    }

    private static bool HasVideo(string folder) =>
        Directory.Exists(folder) && Directory.EnumerateFiles(folder).Any(file => _videoExtensions.Contains(Path.GetExtension(file)));

    private static string Normalized(string folder) => Path.TrimEndingDirectorySeparator(Path.GetFullPath(folder));

    private void DeleteIfEmpty(string folder)
    {
        if (Directory.Exists(folder) && !Directory.EnumerateFileSystemEntries(folder).Any())
        {
            TryDelete(folder);
        }
    }

    private void TryDelete(string folder)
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
            _logger.LogDebug(exception, "Couldn't clear {Folder}", folder);
        }
    }
}

/// <summary>What became of fetching a trailer's captions.</summary>
internal enum CaptionsOutcome
{
    /// <summary>None were fetched: YouTube has none in its languages, or they failed.</summary>
    None,

    /// <summary>Some were fetched.</summary>
    Fetched,

    /// <summary>YouTube turned the server away.</summary>
    Blocked,
}
