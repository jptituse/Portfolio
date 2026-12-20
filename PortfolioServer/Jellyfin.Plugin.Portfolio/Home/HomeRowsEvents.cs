using Jellyfin.Data.Enums;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.Movies;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Controller.Library;
using MediaBrowser.Model.Entities;
using Microsoft.Extensions.Hosting;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Tells Home's rows (<see cref="HomeRowsService"/>) as the library changes, and as what someone watched changes, so
/// they're made again: movies, shows, their seasons and episodes, and collections added, removed or changed, and
/// anything someone marks watched, rates, likes or finishes playing. Playback's progress doesn't count: it's saved
/// every few seconds as something plays, and Home's own Continue Watching follows it.
/// </summary>
internal sealed class HomeRowsEvents : IHostedService
{
    private readonly HomeRowsService _rows;
    private readonly ILibraryManager _library;
    private readonly IUserDataManager _userData;

    /// <summary>Initializes a new instance of the <see cref="HomeRowsEvents"/> class.</summary>
    /// <param name="rows">Home's rows.</param>
    /// <param name="library">The server's library.</param>
    /// <param name="userData">What everyone watched.</param>
    public HomeRowsEvents(HomeRowsService rows, ILibraryManager library, IUserDataManager userData)
    {
        _rows = rows;
        _library = library;
        _userData = userData;
    }

    /// <inheritdoc/>
    public Task StartAsync(CancellationToken cancellationToken)
    {
        _library.ItemAdded += OnItemChanged;
        _library.ItemRemoved += OnItemChanged;
        _library.ItemUpdated += OnItemChanged;
        _userData.UserDataSaved += OnUserDataSaved;
        return Task.CompletedTask;
    }

    /// <inheritdoc/>
    public Task StopAsync(CancellationToken cancellationToken)
    {
        _library.ItemAdded -= OnItemChanged;
        _library.ItemRemoved -= OnItemChanged;
        _library.ItemUpdated -= OnItemChanged;
        _userData.UserDataSaved -= OnUserDataSaved;
        return Task.CompletedTask;
    }

    /// <summary>Whether a change to <paramref name="item"/> can change Home's rows.</summary>
    /// <param name="item">What changed.</param>
    /// <returns>Whether it can.</returns>
    internal static bool Matters(BaseItem? item) => item is Movie or Series or Season or Episode or BoxSet or MusicVideo;

    /// <summary>Whether a change to what someone watched, for <paramref name="reason"/>, can change their rows.</summary>
    /// <param name="reason">Why it was saved.</param>
    /// <returns>Whether it can.</returns>
    internal static bool Matters(UserDataSaveReason reason) => reason != UserDataSaveReason.PlaybackProgress;

    private void OnItemChanged(object? sender, ItemChangeEventArgs change)
    {
        if (Matters(change.Item))
        {
            _rows.LibraryChanged();
        }
    }

    private void OnUserDataSaved(object? sender, UserDataSaveEventArgs saved)
    {
        if (Matters(saved.SaveReason) && saved.UserId != Guid.Empty)
        {
            _rows.Watched(saved.UserId);
        }
    }
}
