using System.Reflection;
using Jellyfin.Plugin.Portfolio.Home;
using MediaBrowser.Common.Net;
using MediaBrowser.Controller.Configuration;
using MediaBrowser.Model.Plugins;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Web;

/// <summary>
/// Puts Portfolio's rows on the web's Home as the admin has it: registers their sections with Home Screen Sections
/// (HSS) and adds them to its settings, and has File Transformation put Portfolio's script in the web client's page;
/// once turned off, takes them out of HSS's settings again (mine), as HSS can't forget a section registered.
/// </summary>
internal sealed class WebHomeSetup
{
    private readonly Func<string, Assembly?> _loaded;
    private readonly ILogger _logger;
    private readonly object _lock = new();
    private bool _registered;
    private bool _transforms;

    /// <summary>Initializes a new instance of the <see cref="WebHomeSetup"/> class.</summary>
    /// <param name="loaded">A plugin's assembly as the server loaded it, by name.</param>
    /// <param name="logger">The log.</param>
    internal WebHomeSetup(Func<string, Assembly?> loaded, ILogger logger)
    {
        _loaded = loaded;
        _logger = logger;
    }

    /// <summary>Puts the rows on the web's Home, or takes them off, as <paramref name="settings"/> say.</summary>
    /// <param name="settings">The admin's choices.</param>
    /// <returns>Whether there's nothing more to try until the admin changes something: false if HSS didn't take them,
    /// as it won't before it has started.</returns>
    internal bool Apply(WebHomeSettings settings)
    {
        lock (_lock)
        {
            var hss = _loaded(HomeScreenSections.AssemblyName);
            if (!settings.IsOn)
            {
                WebHome.Status = WebHomeStatus.Off;
                if (hss is not null)
                {
                    try
                    {
                        if (HomeScreenSections.RemoveSettings(hss, section => WebHome.SlotOf(section) is not null) > 0)
                        {
                            _logger.LogInformation("Took Portfolio's rows out of Home Screen Sections");
                        }
                    }
                    catch (Exception exception)
                    {
                        _logger.LogWarning(exception, "Couldn't take Portfolio's rows out of Home Screen Sections");
                    }
                }

                return true;
            }

            if (hss is null)
            {
                WebHome.Status = WebHomeStatus.NeedsHomeScreenSections;
                return true;
            }

            try
            {
                var slots = Enumerable.Range(1, WebHome.SlotCount).ToList();
                if (!_registered)
                {
                    HomeScreenSections.Register(hss, slots.Select(HomeScreenSections.SectionPayload));
                    _registered = true;
                }

                if (HomeScreenSections.AddSettings(hss, [.. slots.Select(WebHome.SectionId)], WebHome.FirstOrderIndex) is > 0 and var added)
                {
                    _logger.LogInformation("Added {Count} of Portfolio's rows to Home Screen Sections", added);
                }
            }
            catch (Exception exception)
            {
                WebHome.Status = WebHomeStatus.Failed;
                _logger.LogWarning(exception, "Home Screen Sections didn't take Portfolio's rows");
                return false;
            }

            if (_loaded(HomeScreenSections.FileTransformationName) is not { } fileTransformation)
            {
                WebHome.Status = WebHomeStatus.NeedsFileTransformation;
                return true;
            }

            if (!_transforms)
            {
                try
                {
                    HomeScreenSections.Transform(fileTransformation, HomeScreenSections.ScriptPayload());
                    _transforms = true;
                }
                catch (Exception exception)
                {
                    WebHome.Status = WebHomeStatus.Failed;
                    _logger.LogWarning(exception, "File Transformation didn't take Portfolio's script");
                    return false;
                }
            }

            WebHome.Status = WebHomeStatus.Shown;
            return true;
        }
    }

    /// <summary>Where showing the rows has got to now: <see cref="WebHomeStatus.HomeScreenSectionsOff"/> while HSS's own
    /// setting is off, else as it was last put.</summary>
    /// <returns>The status.</returns>
    internal WebHomeStatus Status() =>
        WebHome.Status == WebHomeStatus.Shown && _loaded(HomeScreenSections.AssemblyName) is { } hss && HomeScreenSections.IsOn(hss) == false
            ? WebHomeStatus.HomeScreenSectionsOff
            : WebHome.Status;
}

/// <summary>
/// Puts Portfolio's rows on the web's Home as the server starts, once HSS has had time to start (Jellyfin Enhanced's
/// 10 s), trying again a while if HSS doesn't take them, and again whenever the admin changes the plugin's settings.
/// </summary>
internal sealed class WebHomeStartup : BackgroundService
{
    /// <summary>How long after the server starts the rows are put there.</summary>
    internal static readonly TimeSpan StartDelay = TimeSpan.FromSeconds(10);

    /// <summary>How long it waits to try again, mine.</summary>
    internal static readonly TimeSpan RetryDelay = TimeSpan.FromSeconds(15);

    /// <summary>How many times it tries, mine.</summary>
    internal const int Attempts = 20;

    private readonly ILogger<WebHomeStartup> _logger;
    private readonly WebHomeSetup _setup;

    /// <summary>Initializes a new instance of the <see cref="WebHomeStartup"/> class.</summary>
    /// <param name="rows">Everyone's Home rows, which the rows' sections read.</param>
    /// <param name="configuration">The server's settings, for its own path.</param>
    /// <param name="logger">The log.</param>
    public WebHomeStartup(HomeRowsService rows, IServerConfigurationManager configuration, ILogger<WebHomeStartup> logger)
    {
        _logger = logger;
        WebHome.Rows = rows;
        WebHome.Logger = logger;
        WebHome.BasePath = WebHome.PathOf(configuration.GetNetworkConfiguration().BaseUrl);
        _setup = new WebHomeSetup(HomeScreenSections.Loaded, logger);
        Current = _setup;
    }

    /// <summary>Gets the setup, which the admin's page asks for its status.</summary>
    internal static WebHomeSetup? Current { get; private set; }

    /// <inheritdoc/>
    public override void Dispose()
    {
        if (Plugin.Instance is { } plugin)
        {
            plugin.ConfigurationChanged -= OnConfigurationChanged;
        }

        base.Dispose();
    }

    /// <inheritdoc/>
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        try
        {
            await Task.Delay(StartDelay, stoppingToken).ConfigureAwait(false);
            if (Plugin.Instance is { } plugin)
            {
                plugin.ConfigurationChanged += OnConfigurationChanged;
            }

            for (var attempt = 1; !_setup.Apply(WebHomeSettings.Current) && attempt < Attempts; attempt++)
            {
                await Task.Delay(RetryDelay, stoppingToken).ConfigureAwait(false);
            }
        }
        catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
        {
        }
    }

    private void OnConfigurationChanged(object? sender, BasePluginConfiguration configuration) =>
        _ = Task.Run(() =>
        {
            try
            {
                _setup.Apply(WebHomeSettings.Current);
            }
            catch (Exception exception)
            {
                _logger.LogWarning(exception, "Couldn't put Portfolio's rows on the web's Home");
            }
        });
}
