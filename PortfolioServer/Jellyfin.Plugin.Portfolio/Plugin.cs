using Jellyfin.Plugin.Portfolio.Configuration;
using MediaBrowser.Common.Configuration;
using MediaBrowser.Common.Plugins;
using MediaBrowser.Model.Plugins;
using MediaBrowser.Model.Serialization;

namespace Jellyfin.Plugin.Portfolio;

/// <summary>
/// Portfolio's plugin: every server-side feature the app gains, so a server installs one thing.
/// </summary>
public class Plugin : BasePlugin<PluginConfiguration>, IHasWebPages
{
    /// <summary>The plugin's identifier, as in build.yaml.</summary>
    public static readonly Guid PluginId = new("0d674367-42ff-4e17-ac5f-a5da24e8b52f");

    /// <summary>Initializes a new instance of the <see cref="Plugin"/> class.</summary>
    /// <param name="applicationPaths">The server's paths.</param>
    /// <param name="xmlSerializer">What reads and writes the plugin's settings.</param>
    public Plugin(IApplicationPaths applicationPaths, IXmlSerializer xmlSerializer)
        : base(applicationPaths, xmlSerializer)
    {
        Instance = this;
    }

    /// <summary>Gets the plugin as the server loaded it.</summary>
    public static Plugin? Instance { get; private set; }

    /// <inheritdoc />
    public override string Name => "Portfolio";

    /// <inheritdoc />
    public override Guid Id => PluginId;

    /// <inheritdoc />
    public override string Description =>
        "Server-side features for Portfolio, the Jellyfin app for Apple TV, such as downloading trailers.";

    /// <summary>Gets the folder the plugin keeps the tools it downloads in, such as yt-dlp.</summary>
    public string ToolsFolderPath => Path.Combine(DataFolderPath, "tools");

    /// <inheritdoc />
    public IEnumerable<PluginPageInfo> GetPages() =>
    [
        new PluginPageInfo
        {
            Name = Name,
            EmbeddedResourcePath = $"{GetType().Namespace}.Configuration.configPage.html",
        },
    ];
}
