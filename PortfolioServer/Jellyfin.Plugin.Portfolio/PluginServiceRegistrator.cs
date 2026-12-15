using Jellyfin.Plugin.Portfolio.Home;
using Jellyfin.Plugin.Portfolio.Seerr;
using Jellyfin.Plugin.Portfolio.Tools;
using Jellyfin.Plugin.Portfolio.Trailers;
using Jellyfin.Plugin.Portfolio.Web;
using MediaBrowser.Controller;
using MediaBrowser.Controller.Plugins;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;
using Microsoft.Extensions.Logging;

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
        serviceCollection.AddSingleton<ICaptionLanguages, CaptionLanguages>();
        serviceCollection.AddSingleton<TrailerDownloader>();
        serviceCollection.AddSingleton<TrailerStreams>();

        // Seerr's cookies stay out of it: a CSRF secret is sent with the one request it's for.
        serviceCollection.AddHttpClient(SeerrConnection.HttpClientName)
            .ConfigurePrimaryHttpMessageHandler(() => new SocketsHttpHandler { UseCookies = false, AutomaticDecompression = System.Net.DecompressionMethods.All });
        serviceCollection.AddSingleton<SeerrConnection>();
        serviceCollection.AddSingleton<TitleChecks>();

        serviceCollection.AddSingleton<IHomeLibrary, HomeLibrary>();
        serviceCollection.AddSingleton<IHomeSeerr, HomeSeerr>();
        serviceCollection.AddSingleton(provider => new HomeRowsService(
            provider.GetRequiredService<IHomeLibrary>(),
            provider.GetRequiredService<IHomeSeerr>(),
            provider.GetRequiredService<SeerrConnection>(),
            provider.GetRequiredService<TimeProvider>(),
            provider.GetRequiredService<ILogger<HomeRowsService>>()));
        serviceCollection.AddHostedService<HomeRowsEvents>();

        // Portfolio's rows on the web's Home, through Home Screen Sections: titled for whoever asks for its sections.
        serviceCollection.AddSingleton<WebHomeFilter>();
        serviceCollection.Configure<MvcOptions>(options => options.Filters.AddService<WebHomeFilter>());
        serviceCollection.AddHostedService<WebHomeStartup>();
    }
}
