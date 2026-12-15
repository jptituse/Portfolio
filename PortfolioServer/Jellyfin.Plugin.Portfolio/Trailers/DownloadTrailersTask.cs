using MediaBrowser.Common.Configuration;
using MediaBrowser.Controller.MediaEncoding;
using MediaBrowser.Model.Configuration;
using MediaBrowser.Model.Tasks;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>
/// Download Trailers, on the dashboard's scheduled tasks: every night, and after each library scan
/// (<see cref="DownloadTrailersAfterScan"/>), while the plugin's settings have it on.
/// </summary>
public class DownloadTrailersTask : IScheduledTask
{
    private readonly ITrailerTools _tools;
    private readonly TrailerDownloader _downloader;
    private readonly IMediaEncoder _mediaEncoder;
    private readonly IApplicationPaths _applicationPaths;
    private readonly IConfigurationManager _configurationManager;
    private readonly ICaptionLanguages _captionLanguages;
    private readonly ILogger<DownloadTrailersTask> _logger;

    /// <summary>Initializes a new instance of the <see cref="DownloadTrailersTask"/> class.</summary>
    /// <param name="tools">yt-dlp, Deno and the server's ffmpeg.</param>
    /// <param name="downloader">What downloads the trailers.</param>
    /// <param name="mediaEncoder">The server's ffmpeg.</param>
    /// <param name="applicationPaths">The server's paths.</param>
    /// <param name="configurationManager">The server's settings, for how it tone-maps HDR.</param>
    /// <param name="captionLanguages">The languages the server's users see subtitles in, which trailers' captions are fetched in.</param>
    /// <param name="logger">Where it says what it did.</param>
    public DownloadTrailersTask(
        ITrailerTools tools,
        TrailerDownloader downloader,
        IMediaEncoder mediaEncoder,
        IApplicationPaths applicationPaths,
        IConfigurationManager configurationManager,
        ICaptionLanguages captionLanguages,
        ILogger<DownloadTrailersTask> logger)
    {
        _tools = tools;
        _downloader = downloader;
        _mediaEncoder = mediaEncoder;
        _applicationPaths = applicationPaths;
        _configurationManager = configurationManager;
        _captionLanguages = captionLanguages;
        _logger = logger;
    }

    /// <inheritdoc />
    public string Name => "Download Trailers";

    /// <inheritdoc />
    public string Key => "PortfolioDownloadTrailers";

    /// <inheritdoc />
    public string Description =>
        "Downloads each movie's and show's trailer from YouTube into a trailers folder beside it, with its captions in the languages the server's users see subtitles in, or makes a clip of it where there's none, while Portfolio's settings have it on.";

    /// <inheritdoc />
    public string Category => "Portfolio";

    /// <inheritdoc />
    public async Task ExecuteAsync(IProgress<double> progress, CancellationToken cancellationToken)
    {
        if (Plugin.Instance is not { } plugin)
        {
            return;
        }

        var settings = plugin.Configuration;
        if (!settings.DownloadsTrailers || !(settings.DownloadsMovieTrailers || settings.DownloadsShowTrailers))
        {
            _logger.LogDebug("Trailers are off in Portfolio's settings");
            progress.Report(100);
            return;
        }

        // Checked against their latest releases each run: YouTube changes often enough that an old yt-dlp stops working.
        if (await _tools.GetAsync(TimeSpan.Zero, cancellationToken).ConfigureAwait(false) is not { } tools)
        {
            _logger.LogError("Trailers wait until the next run, without yt-dlp or Deno");
            progress.Report(100);
            return;
        }

        var run = new TrailerRun(
            settings.DownloadsMovieTrailers,
            settings.DownloadsShowTrailers,
            settings.MakesClips,
            tools.YtDlp,
            tools.Deno,
            tools.Ffmpeg,
            ToneMapping(),
            Path.Combine(_applicationPaths.TempDirectory, "portfolio-trailers"),
            Path.Combine(plugin.DataFolderPath, "trailers.json"),
            string.IsNullOrEmpty(_mediaEncoder.ProbePath) ? null : _mediaEncoder.ProbePath,
            Captions.Wanted(_captionLanguages));
        var summary = await _downloader.RunAsync(run, progress, cancellationToken).ConfigureAwait(false);
        _logger.LogInformation(
            "Downloaded {Downloaded} trailers, fetched captions for {Captioned}, made {Converted} H.264 and made {Clipped} clips; {Unavailable} trailers aren't on YouTube any more, and {Failed} trailers or clips failed",
            summary.Downloaded,
            summary.Captioned,
            summary.Converted,
            summary.Clipped,
            summary.Unavailable,
            summary.Failed);
    }

    /// <inheritdoc />
    public IEnumerable<TaskTriggerInfo> GetDefaultTriggers() =>
    [
        // At night, mine: a first run on a large library takes hours, as yt-dlp pauses between trailers.
        new TaskTriggerInfo { Type = TaskTriggerInfoType.DailyTrigger, TimeOfDayTicks = TimeSpan.FromHours(4).Ticks },
    ];

    /// <summary>
    /// How the server tone-maps HDR in software, as its playback settings say, else null where its ffmpeg has
    /// no tonemapx, as only jellyfin-ffmpeg has.
    /// </summary>
    private ToneMapping? ToneMapping()
    {
        if (!_mediaEncoder.SupportsFilter("tonemapx"))
        {
            return null;
        }

        EncodingOptions options = _configurationManager.GetEncodingOptions();
        return new ToneMapping(
            options.TonemappingAlgorithm.ToString(),
            options.TonemappingDesat,
            options.TonemappingPeak,
            options.TonemappingParam,
            options.TonemappingRange.ToString());
    }
}
