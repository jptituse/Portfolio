using System.IO.Compression;
using MediaBrowser.Common.Net;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Tools;

/// <summary>
/// Downloads yt-dlp and Deno into a folder of the plugin's, and keeps them current with their latest
/// releases. YouTube changes often enough that a yt-dlp more than a few weeks old can stop working, so
/// they're checked each time they're needed rather than shipped with the plugin. Each download is checked
/// against the checksum its project publishes with the release, and never with yt-dlp's own update, which
/// older builds made open to tampering on the way.
/// </summary>
public class ToolInstaller
{
    /// <summary>Where yt-dlp's latest release's files are.</summary>
    internal const string YtDlpReleases = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/";

    /// <summary>Where Deno's latest release's files are.</summary>
    internal const string DenoReleases = "https://github.com/denoland/deno/releases/latest/download/";

    private readonly IHttpClientFactory _httpClientFactory;
    private readonly ILogger<ToolInstaller> _logger;

    /// <summary>Initializes a new instance of the <see cref="ToolInstaller"/> class.</summary>
    /// <param name="httpClientFactory">The server's HTTP clients.</param>
    /// <param name="logger">Where it says what it did.</param>
    public ToolInstaller(IHttpClientFactory httpClientFactory, ILogger<ToolInstaller> logger)
    {
        _httpClientFactory = httpClientFactory;
        _logger = logger;
    }

    /// <summary>
    /// Makes sure yt-dlp's latest release for the server is in <paramref name="folder"/>, downloading it if
    /// it isn't there or has changed.
    /// </summary>
    /// <param name="folder">Where the plugin keeps its tools.</param>
    /// <param name="platform">The server's builds.</param>
    /// <param name="cancellationToken">Stops it.</param>
    /// <returns>yt-dlp's path.</returns>
    public Task<string> EnsureYtDlpAsync(string folder, ToolPlatform platform, CancellationToken cancellationToken) =>
        EnsureAsync(
            "yt-dlp",
            Path.Combine(folder, platform.YtDlpFileName),
            async token => Checksums.Find(await GetStringAsync(YtDlpReleases + "SHA2-256SUMS", token).ConfigureAwait(false), platform.YtDlpAsset),
            async (expected, temporary, token) =>
            {
                await DownloadAsync(YtDlpReleases + platform.YtDlpAsset, temporary, token).ConfigureAwait(false);
                await VerifyAsync(temporary, expected, "yt-dlp", token).ConfigureAwait(false);
            },
            cancellationToken);

    /// <summary>
    /// Makes sure Deno's latest release for the server is in <paramref name="folder"/>, downloading it if it
    /// isn't there or has changed. yt-dlp runs YouTube's scripts with it, without which some formats are
    /// missing, and in time YouTube won't work at all.
    /// </summary>
    /// <param name="folder">Where the plugin keeps its tools.</param>
    /// <param name="platform">The server's builds.</param>
    /// <param name="cancellationToken">Stops it.</param>
    /// <returns>Deno's path.</returns>
    public Task<string> EnsureDenoAsync(string folder, ToolPlatform platform, CancellationToken cancellationToken)
    {
        var release = $"deno-{platform.DenoTarget}";
        return EnsureAsync(
            "Deno",
            Path.Combine(folder, platform.DenoFileName),
            // Deno publishes the checksum of the program itself beside its zip's, so whether the one here is
            // current is known without downloading the zip.
            async token => Checksums.Find(await GetStringAsync($"{DenoReleases}{release}.sha256sum", token).ConfigureAwait(false), platform.DenoFileName),
            async (expected, temporary, token) =>
            {
                var zipChecksum = Checksums.Find(await GetStringAsync($"{DenoReleases}{release}.zip.sha256sum", token).ConfigureAwait(false), $"{release}.zip")
                    ?? throw new InvalidDataException($"Deno's release has no checksum for {release}.zip");
                var zip = temporary + ".zip";
                try
                {
                    await DownloadAsync($"{DenoReleases}{release}.zip", zip, token).ConfigureAwait(false);
                    await VerifyAsync(zip, zipChecksum, "Deno", token).ConfigureAwait(false);
                    using (var archive = await ZipFile.OpenReadAsync(zip, token).ConfigureAwait(false))
                    {
                        var entry = archive.GetEntry(platform.DenoFileName)
                            ?? throw new InvalidDataException($"Deno's zip has no {platform.DenoFileName}");
                        await entry.ExtractToFileAsync(temporary, overwrite: true, token).ConfigureAwait(false);
                    }

                    await VerifyAsync(temporary, expected, "Deno", token).ConfigureAwait(false);
                }
                finally
                {
                    File.Delete(zip);
                }
            },
            cancellationToken);
    }

    private async Task<string> EnsureAsync(
        string name,
        string path,
        Func<CancellationToken, Task<string?>> latestChecksum,
        Func<string, string, CancellationToken, Task> download,
        CancellationToken cancellationToken)
    {
        var temporary = path + ".download";
        try
        {
            var expected = await latestChecksum(cancellationToken).ConfigureAwait(false)
                ?? throw new InvalidDataException($"{name}'s latest release has no checksum for this server's build");
            if (File.Exists(path) && await Checksums.OfFileAsync(path, cancellationToken).ConfigureAwait(false) == expected)
            {
                return path;
            }

            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            await download(expected, temporary, cancellationToken).ConfigureAwait(false);
            if (!OperatingSystem.IsWindows())
            {
                File.SetUnixFileMode(
                    temporary,
                    UnixFileMode.UserRead | UnixFileMode.UserWrite | UnixFileMode.UserExecute
                        | UnixFileMode.GroupRead | UnixFileMode.GroupExecute
                        | UnixFileMode.OtherRead | UnixFileMode.OtherExecute);
            }

            File.Move(temporary, path, overwrite: true);
            _logger.LogInformation("Installed {Tool}'s latest release at {Path}", name, path);
            return path;
        }
        catch (Exception exception) when (!cancellationToken.IsCancellationRequested && File.Exists(path))
        {
            // GitHub out of reach or too slow (a timeout is a TaskCanceledException), or a download that
            // didn't check out: the one here still works for now.
            _logger.LogWarning(exception, "Couldn't update {Tool}, so the one at {Path} is used", name, path);
            return path;
        }
        finally
        {
            File.Delete(temporary);
        }
    }

    private async Task<string> GetStringAsync(string url, CancellationToken cancellationToken)
    {
        using var client = _httpClientFactory.CreateClient(NamedClient.Default);
        return await client.GetStringAsync(url, cancellationToken).ConfigureAwait(false);
    }

    private async Task DownloadAsync(string url, string path, CancellationToken cancellationToken)
    {
        using var client = _httpClientFactory.CreateClient(NamedClient.Default);
        using var response = await client.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, cancellationToken).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        var file = File.Create(path);
        await using (file.ConfigureAwait(false))
        {
            await response.Content.CopyToAsync(file, cancellationToken).ConfigureAwait(false);
        }
    }

    private static async Task VerifyAsync(string path, string expected, string name, CancellationToken cancellationToken)
    {
        if (await Checksums.OfFileAsync(path, cancellationToken).ConfigureAwait(false) != expected)
        {
            throw new InvalidDataException($"{name}'s download doesn't match its release's checksum");
        }
    }
}
