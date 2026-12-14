using MediaBrowser.Model.Plugins;

namespace Jellyfin.Plugin.Portfolio.Configuration;

/// <summary>
/// The plugin's settings, which the server's admin sets on its page in the dashboard.
/// </summary>
public class PluginConfiguration : BasePluginConfiguration
{
    /// <summary>
    /// Gets or sets a value indicating whether trailers are downloaded. Off until the admin turns it on,
    /// since it writes into the library's folders.
    /// </summary>
    public bool DownloadsTrailers { get; set; }

    /// <summary>Gets or sets a value indicating whether movies' trailers are downloaded.</summary>
    public bool DownloadsMovieTrailers { get; set; } = true;

    /// <summary>Gets or sets a value indicating whether shows' trailers are downloaded.</summary>
    public bool DownloadsShowTrailers { get; set; } = true;

    /// <summary>
    /// Gets or sets a value indicating whether a movie or show with no trailer on YouTube, or one YouTube won't
    /// give, gets a clip of itself instead, until a trailer comes.
    /// </summary>
    public bool MakesClips { get; set; } = true;

    /// <summary>
    /// Gets or sets a value indicating whether the app may ask for a trailer on YouTube to be streamed through
    /// the server, for a title it doesn't have. On unless the admin turns it off: it writes only into the
    /// server's cache, and only for what someone asks to see.
    /// </summary>
    public bool StreamsTrailers { get; set; } = true;

    /// <summary>
    /// Gets or sets the yt-dlp to use, else empty, when the plugin downloads yt-dlp itself and keeps it
    /// current.
    /// </summary>
    public string YtDlpPath { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets the Deno yt-dlp runs YouTube's scripts with, else empty, when the plugin downloads
    /// Deno itself and keeps it current.
    /// </summary>
    public string DenoPath { get; set; } = string.Empty;
}
