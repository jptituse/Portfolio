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

    /// <summary>
    /// Gets or sets the address of the Seerr that goes with the server, such as <c>http://192.168.1.2:5055</c>,
    /// else empty, when Portfolio's apps reach no Seerr through the server.
    /// </summary>
    public string SeerrUrl { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets Seerr's API key (Seerr's Settings › General), which the plugin acts with as each person's
    /// own Seerr account, never as Seerr's admin.
    /// </summary>
    public string SeerrApiKey { get; set; } = string.Empty;

    /// <summary>
    /// Gets or sets a value indicating whether someone on the server with no Seerr account is given one, as
    /// Seerr's own Import Jellyfin Users does, with Seerr's default permissions, the first time their app
    /// reaches Seerr through the server. On unless the admin turns it off.
    /// </summary>
    public bool ImportsSeerrUsers { get; set; } = true;

    /// <summary>
    /// Gets or sets a value indicating whether the server makes the Home rows Portfolio's apps show, ranked for each
    /// person from what they watch, and keeps them, rather than each app making its own, in a fixed order. On unless
    /// the admin turns it off (mine).
    /// </summary>
    public bool MakesHomeRows { get; set; } = true;

    /// <summary>
    /// Gets or sets a value indicating whether those rows show on Jellyfin's web Home too, through the Home Screen
    /// Sections plugin. Off until the admin turns it on (mine), since it adds Portfolio's rows to that plugin's
    /// settings.
    /// </summary>
    public bool ShowsHomeRowsOnWeb { get; set; }

    /// <summary>
    /// Gets or sets a value indicating whether Seerr's titles show among them there, to request, as in Portfolio's
    /// apps. On unless the admin turns it off (mine, in the plan the owner took).
    /// </summary>
    public bool ShowsSeerrOnWeb { get; set; } = true;
}
