using Jellyfin.Plugin.Portfolio.Tools;
using Jellyfin.Plugin.Portfolio.Trailers;
using MediaBrowser.Controller;
using MediaBrowser.Controller.Plugins;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace Jellyfin.Plugin.Portfolio;

/// <summary>Adds the plugin's services to the server's.</summary>
public class PluginServiceRegistrator : IPluginServiceRegistrator
{
    /// <inheritdoc />
    public void RegisterServices(IServiceCollection serviceCollection, IServerApplicationHost applicationHost)
    {
        serviceCollection.TryAddSingleton(TimeProvider.System);
        serviceCollection.AddSingleton<ToolInstaller>();
        serviceCollection.AddSingleton<ITrailerTools, TrailerTools>();
        serviceCollection.AddSingleton<IProcessRunner, ProcessRunner>();
        serviceCollection.AddSingleton<YouTubeGate>();
        serviceCollection.AddSingleton<ITrailerLibrary, TrailerLibrary>();
        serviceCollection.AddSingleton<TrailerDownloader>();
        serviceCollection.AddSingleton<TrailerStreams>();
    }
}
