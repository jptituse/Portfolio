using Jellyfin.Plugin.Portfolio.Configuration;
using Jellyfin.Plugin.Portfolio.Tools;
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
    private readonly ToolInstaller _toolInstaller;
    private readonly TrailerDownloader _downloader;
    private readonly IMediaEncoder _mediaEncoder;
    private readonly IApplicationPaths _applicationPaths;
    private readonly IConfigurationManager _configurationManager;
    private readonly ILogger<DownloadTrailersTask> _logger;

    /// <summary>Initializes a new instance of the <see cref="DownloadTrailersTask"/> class.</summary>
    /// <param name="toolInstaller">What keeps yt-dlp and Deno current.</param>
    /// <param name="downloader">What downloads the trailers.</param>
    /// <param name="mediaEncoder">The server's ffmpeg.</param>
    /// <param name="applicationPaths">The server's paths.</param>
    /// <param name="configurationManager">The server's settings, for how it tone-maps HDR.</param>
    /// <param name="logger">Where it says what it did.</param>
    public DownloadTrailersTask(
        ToolInstaller toolInstaller,
        TrailerDownloader downloader,
        IMediaEncoder mediaEncoder,
        IApplicationPaths applicationPaths,
        IConfigurationManager configurationManager,
        ILogger<DownloadTrailersTask> logger)
    {
        _toolInstaller = toolInstaller;
        _downloader = downloader;
        _mediaEncoder = mediaEncoder;
        _applicationPaths = applicationPaths;
        _configurationManager = configurationManager;
        _logger = logger;
    }

    /// <inheritdoc />
    public string Name => "Download Trailers";

    /// <inheritdoc />
    public string Key => "PortfolioDownloadTrailers";

    /// <inheritdoc />
    public string Description =>
        "Downloads each movie's and show's trailer from YouTube into a trailers folder beside it, or makes a clip of it where there's none, while Portfolio's settings have it on.";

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

        var tools = await ToolsAsync(settings, plugin.ToolsFolderPath, cancellationToken).ConfigureAwait(false);
        if (tools is not var (ytDlp, deno))
        {
            progress.Report(100);
            return;
        }

        var encoder = _mediaEncoder.EncoderPath;
        var run = new TrailerRun(
            settings.DownloadsMovieTrailers,
            settings.DownloadsShowTrailers,
            settings.MakesClips,
            ytDlp,
            deno,
            string.IsNullOrEmpty(encoder) ? null : encoder,
            ToneMapping(),
            Path.Combine(_applicationPaths.TempDirectory, "portfolio-trailers"),
            Path.Combine(plugin.DataFolderPath, "trailers.json"));
        var summary = await _downloader.RunAsync(run, progress, cancellationToken).ConfigureAwait(false);
        _logger.LogInformation(
            "Downloaded {Downloaded} trailers and made {Clipped} clips; {Unavailable} trailers aren't on YouTube any more, and {Failed} trailers or clips failed",
            summary.Downloaded,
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

    /// <summary>The yt-dlp and Deno to run: those the settings name, else the plugin's own, kept current.</summary>
    private async Task<(string YtDlp, string Deno)?> ToolsAsync(PluginConfiguration settings, string folder, CancellationToken cancellationToken)
    {
        var platform = ToolPlatform.Current;
        if (platform is null && (string.IsNullOrWhiteSpace(settings.YtDlpPath) || string.IsNullOrWhiteSpace(settings.DenoPath)))
        {
            _logger.LogError("yt-dlp or Deno has no build for this server, so set where they are in Portfolio's settings");
            return null;
        }

        try
        {
            var ytDlp = string.IsNullOrWhiteSpace(settings.YtDlpPath)
                ? await _toolInstaller.EnsureYtDlpAsync(folder, platform!, cancellationToken).ConfigureAwait(false)
                : settings.YtDlpPath;
            var deno = string.IsNullOrWhiteSpace(settings.DenoPath)
                ? await _toolInstaller.EnsureDenoAsync(folder, platform!, cancellationToken).ConfigureAwait(false)
                : settings.DenoPath;
            return (ytDlp, deno);
        }
        catch (Exception exception) when (
            exception is HttpRequestException or InvalidDataException or IOException or UnauthorizedAccessException
            // HttpClient's timeout, not the task being stopped.
            || (exception is TaskCanceledException && !cancellationToken.IsCancellationRequested))
        {
            _logger.LogError(exception, "Couldn't install yt-dlp or Deno, so trailers wait until the next run");
            return null;
        }
    }
}
