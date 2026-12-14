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
public sealed record TrailerRun(
    bool Movies,
    bool Shows,
    bool MakesClips,
    string YtDlpPath,
    string DenoPath,
    string? FfmpegPath,
    ToneMapping? ToneMapping,
    string WorkFolder,
    string HistoryPath);

/// <summary>What a run did.</summary>
/// <param name="Downloaded">How many trailers it downloaded.</param>
/// <param name="Clipped">How many clips it made.</param>
/// <param name="Unavailable">How many trailers YouTube won't give.</param>
/// <param name="Failed">How many trailers and clips failed: trailers to try again next run, clips once their file changes.</param>
/// <param name="WasBlocked">Whether YouTube turned the server away, which ended the run.</param>
public sealed record TrailerRunSummary(int Downloaded, int Clipped, int Unavailable, int Failed, bool WasBlocked);

/// <summary>
/// Downloads the trailers of movies and shows that have none of their own into a <c>trailers</c> folder in
/// each one's folder, where the server finds them as local trailers, so apps play them as any file. One
/// with no trailer on YouTube, or one YouTube won't give, gets a clip of itself instead (<see cref="Clips"/>),
/// until a trailer comes.
/// </summary>
public class TrailerDownloader
{
    /// <summary>How long one trailer may take before yt-dlp is stopped.</summary>
    internal static readonly TimeSpan DownloadTimeout = TimeSpan.FromMinutes(15);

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
    /// a time, skipping what's been done before, and stopping if YouTube turns the server away.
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
        int downloaded = 0, clipped = 0, unavailable = 0, failed = 0;
        for (var index = 0; index < candidates.Count; index++)
        {
            cancellationToken.ThrowIfCancellationRequested();
            progress.Report(100.0 * index / candidates.Count);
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
                    progress.Report(100);
                    return new TrailerRunSummary(downloaded, clipped, unavailable, failed, WasBlocked: true);
                }

                switch (await DownloadAsync(item, trailer, trailersFolder, run, cancellationToken).ConfigureAwait(false))
                {
                    case null:
                        downloaded++;
                        history.Record(item.Id, trailer.Url, TrailerOutcome.Downloaded, _timeProvider.GetUtcNow());
                        RemoveClip(item, history);
                        _library.Refresh(item.Id);
                        continue;
                    case DownloadFailure.Unavailable:
                        unavailable++;
                        history.Record(item.Id, trailer.Url, TrailerOutcome.Unavailable, _timeProvider.GetUtcNow());
                        break;
                    case DownloadFailure.Blocked:
                        _youTube.Blocked();
                        _logger.LogWarning("YouTube is turning the server away, so trailers wait until the next run");
                        progress.Report(100);
                        return new TrailerRunSummary(downloaded, clipped, unavailable, failed, WasBlocked: true);
                    case DownloadFailure.Failed:
                        // Not a clip yet: the trailer may download next run.
                        failed++;
                        continue;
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

        progress.Report(100);
        return new TrailerRunSummary(downloaded, clipped, unavailable, failed, WasBlocked: false);
    }

    /// <returns>Null once the trailer's in its folder, else why it isn't.</returns>
    private async Task<DownloadFailure?> DownloadAsync(TrailerCandidate item, RemoteTrailer trailer, string trailersFolder, TrailerRun run, CancellationToken cancellationToken)
    {
        var folderExisted = Directory.Exists(trailersFolder);
        var ffmpegFolder = run.FfmpegPath is null ? null : Path.GetDirectoryName(run.FfmpegPath);
        var arguments = YtDlp.Arguments(trailer.Url, trailersFolder, run.WorkFolder, run.DenoPath, ffmpegFolder);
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
        if (previous is { WasMade: true })
        {
            // Made before, and perhaps deleted since.
            return null;
        }

        if (_library.ClipSourceOf(item.Id) is not { } source)
        {
            _logger.LogDebug("{Item} has no file to make a clip of", item.Name);
            return null;
        }

        if (previous is not null && previous.Source == source.Path)
        {
            // ffmpeg couldn't, and the file's the same.
            return null;
        }

        if (Clips.Obstacle(source, run.ToneMapping) is { } obstacle)
        {
            _logger.LogInformation("{Item} gets no clip: {Reason}", item.Name, obstacle);
            return null;
        }

        var destination = Path.Combine(item.Folder, Clips.FolderName, Clips.FileName);
        if (File.Exists(destination))
        {
            _logger.LogInformation("{Item} has a clip of someone else's at {Path}, so it's left as it is", item.Name, destination);
            return null;
        }

        Directory.CreateDirectory(run.WorkFolder);
        var temporary = Path.Combine(run.WorkFolder, $"clip-{item.Id:N}.mp4");
        try
        {
            var result = await _processRunner.RunAsync(ffmpeg, Clips.Arguments(source, temporary, run.ToneMapping), Clips.Timeout, cancellationToken).ConfigureAwait(false);
            if (result.ExitCode != 0 || !File.Exists(temporary) || new FileInfo(temporary).Length == 0)
            {
                _logger.LogWarning("Couldn't make a clip of {Item} from {Source}: {Error}", item.Name, source.Path, result.Error.Trim());
                history.RecordClip(item.Id, new ClipRecord(source.Path, null, _timeProvider.GetUtcNow()));
                return false;
            }

            Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
            File.Move(temporary, destination);
            history.RecordClip(item.Id, new ClipRecord(source.Path, destination, _timeProvider.GetUtcNow()));
            _logger.LogInformation("Made a clip of {Item} at {Path}", item.Name, destination);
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
