using Jellyfin.Plugin.Portfolio.Tools;
using MediaBrowser.Controller.MediaEncoding;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>The programs trailers are fetched and made with.</summary>
/// <param name="YtDlp">yt-dlp.</param>
/// <param name="Deno">The Deno yt-dlp runs YouTube's scripts with.</param>
/// <param name="Ffmpeg">The server's ffmpeg, else null.</param>
public sealed record TrailerToolPaths(string YtDlp, string Deno, string? Ffmpeg);

/// <summary>Finds the programs trailers are fetched and made with.</summary>
public interface ITrailerTools
{
    /// <summary>
    /// The tools: those the settings name, else the plugin's own, checked against their latest releases if they
    /// were last checked longer than <paramref name="maxAge"/> ago.
    /// </summary>
    /// <param name="maxAge">How long ago they may have been checked: zero to check now.</param>
    /// <param name="cancellationToken">Stops it.</param>
    /// <returns>The tools, else null where they can't be had.</returns>
    Task<TrailerToolPaths?> GetAsync(TimeSpan maxAge, CancellationToken cancellationToken);
}

/// <summary>
/// Finds yt-dlp and Deno, downloading and updating the plugin's own, for the nightly downloads, which check
/// for new releases each run, and for trailers streamed on request, which check at most once a day so a
/// trailer doesn't wait on GitHub.
/// </summary>
public class TrailerTools : ITrailerTools
{
    /// <summary>How long ago the tools may have been checked for a trailer streamed on request, mine.</summary>
    internal static readonly TimeSpan OnRequestMaxAge = TimeSpan.FromDays(1);

    private readonly ToolInstaller _toolInstaller;
    private readonly IMediaEncoder _mediaEncoder;
    private readonly TimeProvider _timeProvider;
    private readonly ILogger<TrailerTools> _logger;
    private readonly SemaphoreSlim _checking = new(1, 1);
    private Checked? _last;

    /// <summary>Initializes a new instance of the <see cref="TrailerTools"/> class.</summary>
    /// <param name="toolInstaller">Downloads yt-dlp and Deno.</param>
    /// <param name="mediaEncoder">The server's ffmpeg.</param>
    /// <param name="timeProvider">The time.</param>
    /// <param name="logger">Where it says what went wrong.</param>
    public TrailerTools(ToolInstaller toolInstaller, IMediaEncoder mediaEncoder, TimeProvider timeProvider, ILogger<TrailerTools> logger)
    {
        _toolInstaller = toolInstaller;
        _mediaEncoder = mediaEncoder;
        _timeProvider = timeProvider;
        _logger = logger;
    }

    /// <inheritdoc />
    public async Task<TrailerToolPaths?> GetAsync(TimeSpan maxAge, CancellationToken cancellationToken)
    {
        if (Plugin.Instance is not { } plugin)
        {
            return null;
        }

        var settings = plugin.Configuration;
        await _checking.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            var now = _timeProvider.GetUtcNow();
            if (_last is { } last
                && now - last.At < maxAge
                && last.YtDlpSetting == settings.YtDlpPath
                && last.DenoSetting == settings.DenoPath)
            {
                return last.Paths with { Ffmpeg = Ffmpeg() };
            }

            var platform = ToolPlatform.Current;
            if (platform is null && (string.IsNullOrWhiteSpace(settings.YtDlpPath) || string.IsNullOrWhiteSpace(settings.DenoPath)))
            {
                _logger.LogError("yt-dlp or Deno has no build for this server, so set where they are in Portfolio's settings");
                return null;
            }

            var ytDlp = string.IsNullOrWhiteSpace(settings.YtDlpPath)
                ? await _toolInstaller.EnsureYtDlpAsync(plugin.ToolsFolderPath, platform!, cancellationToken).ConfigureAwait(false)
                : settings.YtDlpPath;
            var deno = string.IsNullOrWhiteSpace(settings.DenoPath)
                ? await _toolInstaller.EnsureDenoAsync(plugin.ToolsFolderPath, platform!, cancellationToken).ConfigureAwait(false)
                : settings.DenoPath;
            var paths = new TrailerToolPaths(ytDlp, deno, Ffmpeg());
            _last = new Checked(paths, now, settings.YtDlpPath, settings.DenoPath);
            return paths;
        }
        catch (Exception exception) when (
            exception is HttpRequestException or InvalidDataException or IOException or UnauthorizedAccessException
            // HttpClient's timeout, not the caller stopping.
            || (exception is TaskCanceledException && !cancellationToken.IsCancellationRequested))
        {
            _logger.LogError(exception, "Couldn't install yt-dlp or Deno");
            return null;
        }
        finally
        {
            _checking.Release();
        }
    }

    private string? Ffmpeg() => string.IsNullOrEmpty(_mediaEncoder.EncoderPath) ? null : _mediaEncoder.EncoderPath;

    private sealed record Checked(TrailerToolPaths Paths, DateTimeOffset At, string YtDlpSetting, string DenoSetting);
}
