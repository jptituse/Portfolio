using System.Collections.Concurrent;
using Jellyfin.Plugin.Portfolio.Seerr;
using MediaBrowser.Model.Dto;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>Whose Home rows, and how: with Seerr's titles and rows or without, and with adult content among them left
/// out or not.</summary>
/// <param name="User">The person, by their identifier on the server.</param>
/// <param name="UsesSeerr">Whether Seerr's titles and rows are in them.</param>
/// <param name="HidesAdultContent">Whether adult content is left out of Seerr's titles.</param>
internal sealed record HomeRowsKey(Guid User, bool UsesSeerr, bool HidesAdultContent);

/// <summary>Part of someone's Home rows, as <c>GET /Portfolio/Home/Rows</c> answers, in the order they go after
/// Continue Watching, and whether there may be more after them.</summary>
/// <param name="Rows">The rows.</param>
/// <param name="HasMore">Whether there may be more.</param>
public sealed record HomeRowsAnswer(IReadOnlyList<HomeRowAnswer> Rows, bool HasMore);

/// <summary>One of someone's Home rows, as the apps read it.</summary>
/// <param name="Id">Its identifier, the very one the app gives the same row.</param>
/// <param name="Kind">What kind of row it is (<see cref="HomeRowKind"/>), which titles it with <paramref name="Name"/>
/// and <paramref name="Reason"/>.</param>
/// <param name="Name">The name it's titled by: the genre's, the person's, the library's, the movie a recommendation is
/// like, or the collection's; none where its kind alone titles it.</param>
/// <param name="Reason">Why a recommendation's or a person's movies are in it (<see cref="HomeRowReason"/>).</param>
/// <param name="Collection">A collection's row's collection.</param>
/// <param name="Items">Its titles, in order.</param>
public sealed record HomeRowAnswer(string Id, string Kind, string? Name, string? Reason, BaseItemDto? Collection, IReadOnlyList<HomeRowEntry> Items);

/// <summary>One of a row's titles: the server's item, or Seerr's description of one beyond it.</summary>
/// <param name="Item">The server's item, as the server describes it to the person.</param>
/// <param name="Seerr">Seerr's description of it, as JSON, exactly as Seerr wrote it: a movie's <c>MovieResult</c> or a
/// show's <c>TvResult</c>.</param>
/// <param name="SeerrKind"><c>Movie</c> or <c>Show</c>.</param>
/// <param name="HasNewSeason">Whether the server's item is a show listed for a season just added to it; none
/// otherwise.</param>
public sealed record HomeRowEntry(BaseItemDto? Item, string? Seerr, string? SeerrKind, bool? HasNewSeason = null);

/// <summary>
/// Everyone's Home rows, as Portfolio's apps show them after Continue Watching, kept on the server so the apps only
/// read them: each person's are made as they first ask (<see cref="HomeRowsLoad"/>), and kept until they're stale,
/// then made again ahead of the next ask. They go stale once a day (the owner's ask: "We need to update these rows once
/// a day or when their Jellyfin content changes"), as the library changes, and as what the person watched changes,
/// each batched (<see cref="LibraryQuiet"/>, <see cref="WatchingQuiet"/>).
/// <para>A page past the first always comes from the load the person's first page came from, so the pages of one
/// Home never mix two loads. A stale load is made again as soon as it goes stale, and as the first page is next asked
/// for, the new one takes its place once it has that page, else within <see cref="FreshWait"/>, else the old one
/// answers meanwhile.</para>
/// <para>Public, as the daily task that has it must be, and made by the plugin's own registration
/// (<see cref="PluginServiceRegistrator"/>), as what it reads is the plugin's alone.</para>
/// </summary>
public sealed class HomeRowsService : IDisposable
{
    /// <summary>How many rows the first page of the apps' has, which a load made ahead places before it takes the
    /// last one's place: the app's (<c>serverRowsPerAsk</c>).</summary>
    internal const int FirstPageCount = 10;

    /// <summary>The most rows one ask may have, mine.</summary>
    internal const int MaximumLimit = 50;

    /// <summary>How long rows are kept, at most, the owner's "once a day".</summary>
    internal static readonly TimeSpan MaximumAge = TimeSpan.FromDays(1);

    /// <summary>How long rows that couldn't all be made, as when Seerr didn't answer in time, are kept, the app's
    /// (<see cref="HomeRowSource.RowRefreshAfter"/>).</summary>
    internal static readonly TimeSpan IncompleteAge = HomeRowSource.RowRefreshAfter;

    /// <summary>How long the library stays as it is before rows are made again after it changes, mine: a scan changes
    /// many items, one after another.</summary>
    internal static readonly TimeSpan LibraryQuiet = TimeSpan.FromMinutes(1);

    /// <summary>How long what someone watched stays as it is before their rows are made again, mine: finishing
    /// something saves its play state more than once.</summary>
    internal static readonly TimeSpan WatchingQuiet = TimeSpan.FromSeconds(5);

    /// <summary>The longest rows wait to be made again while changes keep coming, mine.</summary>
    internal static readonly TimeSpan LongestQuiet = TimeSpan.FromMinutes(10);

    /// <summary>How long an ask for the first page waits for rows being made again before the last ones answer, mine.</summary>
    internal static readonly TimeSpan FreshWait = TimeSpan.FromSeconds(3);

    /// <summary>How long someone's rows are kept without their asking, mine: after that, they're made as they next
    /// ask.</summary>
    internal static readonly TimeSpan ForgetAfter = TimeSpan.FromDays(7);

    private readonly IHomeLibrary _library;
    private readonly IHomeSeerr _seerr;
    private readonly Func<Guid, CancellationToken, Task<int?>> _seerrAccount;
    private readonly Func<bool> _hasSeerr;
    private readonly TimeProvider _time;
    private readonly ILogger<HomeRowsService> _logger;
    private readonly CancellationTokenSource _shutdown = new();
    private readonly ConcurrentDictionary<HomeRowsKey, Entry> _entries = new();
    private readonly object _quietLock = new();
    private readonly Dictionary<Guid, Quiet> _watchingQuiet = [];
    private Quiet? _libraryQuiet;

    /// <summary>Initializes a new instance of the <see cref="HomeRowsService"/> class.</summary>
    /// <param name="library">The server's library.</param>
    /// <param name="seerr">Seerr's lists.</param>
    /// <param name="connection">The Seerr that goes with the server, whose accounts people ask it as.</param>
    /// <param name="time">The time.</param>
    /// <param name="logger">The log.</param>
    internal HomeRowsService(IHomeLibrary library, IHomeSeerr seerr, SeerrConnection connection, TimeProvider time, ILogger<HomeRowsService> logger)
        : this(library, seerr, connection.AccountOfAsync, () => connection.IsConfigured, time, logger)
    {
    }

    /// <summary>Initializes a new instance of the <see cref="HomeRowsService"/> class.</summary>
    /// <param name="library">The server's library.</param>
    /// <param name="seerr">Seerr's lists.</param>
    /// <param name="seerrAccount">Someone's Seerr account, by their identifier on the server.</param>
    /// <param name="hasSeerr">Whether the server has a Seerr.</param>
    /// <param name="time">The time.</param>
    /// <param name="logger">The log.</param>
    internal HomeRowsService(
        IHomeLibrary library,
        IHomeSeerr seerr,
        Func<Guid, CancellationToken, Task<int?>> seerrAccount,
        Func<bool> hasSeerr,
        TimeProvider time,
        ILogger<HomeRowsService> logger)
    {
        _library = library;
        _seerr = seerr;
        _seerrAccount = seerrAccount;
        _hasSeerr = hasSeerr;
        _time = time;
        _logger = logger;
    }

    /// <summary>Gets a value indicating whether the server has a Seerr, so the rows can have its titles.</summary>
    internal bool HasSeerr => _hasSeerr();

    /// <summary>
    /// Someone's Home rows from <paramref name="startIndex"/>. The first page (from 0) is the start of a Home: it comes
    /// from the newest of their rows made, made now if they're stale, else from the last; the pages after it come from
    /// the load it came from.
    /// </summary>
    /// <param name="key">Whose, and how.</param>
    /// <param name="startIndex">The first row's place, from 0.</param>
    /// <param name="limit">How many rows, at most <see cref="MaximumLimit"/>.</param>
    /// <param name="cancellationToken">The app giving up; the rows go on being made for the next ask.</param>
    /// <returns>The rows, and whether there may be more.</returns>
    internal Task<HomeRowsPage> RowsAsync(HomeRowsKey key, int startIndex, int limit, CancellationToken cancellationToken) =>
        ReadAsync(key, startIndex, limit, startIndex == 0 ? Reading.StartsHome : Reading.GoesOn, null, cancellationToken);

    /// <summary>
    /// The first <paramref name="count"/> of someone's rows for a visit of Jellyfin's web Home (<see cref="Web.WebHome"/>),
    /// as its list of sections is asked for: the newest of their rows made, made now if they're stale, as for the app's
    /// first page, kept for the web from then on. The visit's later pages of sections (the same
    /// <paramref name="visit"/>) keep to them, and so does each row's content and its Seerr titles
    /// (<see cref="WebRowsAsync"/>), so a row's title and what's in it come from the same rows. Unlike the app's first
    /// page, it never changes the rows the app's next pages come from.
    /// </summary>
    /// <param name="key">Whose, and how.</param>
    /// <param name="visit">The visit, by the page hash Home Screen Sections pages its sections with; none when it
    /// doesn't page them, when each ask is a visit of its own.</param>
    /// <param name="count">How many rows, at most <see cref="MaximumLimit"/>.</param>
    /// <param name="cancellationToken">The web giving up; the rows go on being made.</param>
    /// <returns>The rows, and whether there may be more.</returns>
    internal Task<HomeRowsPage> StartWebVisitAsync(HomeRowsKey key, Guid? visit, int count, CancellationToken cancellationToken) =>
        ReadAsync(key, 0, count, Reading.StartsWebVisit, visit, cancellationToken);

    /// <summary>Someone's rows from <paramref name="startIndex"/> as the web's last visit has them
    /// (<see cref="StartWebVisitAsync"/>), else as a visit started now would, as after the server restarted.</summary>
    /// <param name="key">Whose, and how.</param>
    /// <param name="startIndex">The first row's place, from 0.</param>
    /// <param name="limit">How many rows, at most <see cref="MaximumLimit"/>.</param>
    /// <param name="cancellationToken">The web giving up; the rows go on being made.</param>
    /// <returns>The rows, and whether there may be more.</returns>
    internal Task<HomeRowsPage> WebRowsAsync(HomeRowsKey key, int startIndex, int limit, CancellationToken cancellationToken) =>
        ReadAsync(key, startIndex, limit, Reading.GoesOnWebVisit, null, cancellationToken);

    /// <summary>
    /// The server's items in someone's row at <paramref name="index"/> as the web's last visit has it
    /// (<see cref="WebRowsAsync"/>), in order, as the server describes them to them: Home Screen Sections draws them,
    /// and Portfolio's script lays Seerr's titles among them. One they can no longer see is left out.
    /// </summary>
    /// <param name="key">Whose, and how.</param>
    /// <param name="index">The row's place, from 0.</param>
    /// <param name="cancellationToken">The web giving up.</param>
    /// <returns>The items.</returns>
    internal async Task<IReadOnlyList<BaseItemDto>> WebRowItemsAsync(HomeRowsKey key, int index, CancellationToken cancellationToken)
    {
        var page = await WebRowsAsync(key, index, 1, cancellationToken).ConfigureAwait(false);
        if (page.Rows is not [var row])
        {
            return [];
        }

        var ids = row.Titles
            .Where(title => title.IsOnServer)
            .Select(title => Guid.TryParse(title.Id, out var id) ? id : Guid.Empty)
            .Where(id => id != Guid.Empty)
            .Distinct()
            .ToList();
        if (ids.Count == 0)
        {
            return [];
        }

        var described = (await _library.DescribeAsync(key.User, ids, cancellationToken).ConfigureAwait(false)).ToDictionary(item => item.Id);
        return [.. ids.Select(id => described.GetValueOrDefault(id)).OfType<BaseItemDto>()];
    }

    /// <summary>
    /// Someone's Home rows from <paramref name="startIndex"/> as the apps read them (<see cref="RowsAsync"/>): each of
    /// the server's titles, and each collection's row's collection, as the server describes it to them, and each of
    /// Seerr's as Seerr does. A title they can no longer see, as one removed since, is left out.
    /// </summary>
    /// <param name="key">Whose, and how.</param>
    /// <param name="startIndex">The first row's place, from 0.</param>
    /// <param name="limit">How many rows, at most <see cref="MaximumLimit"/>.</param>
    /// <param name="cancellationToken">The app giving up.</param>
    /// <returns>The rows, and whether there may be more.</returns>
    internal async Task<HomeRowsAnswer> AnswerAsync(HomeRowsKey key, int startIndex, int limit, CancellationToken cancellationToken)
    {
        var page = await RowsAsync(key, startIndex, limit, cancellationToken).ConfigureAwait(false);
        var ids = page.Rows
            .SelectMany(row => row.Titles.Where(title => title.IsOnServer).Select(title => title.Id).Append(row.Kind == HomeRowKind.Collection ? row.ItemId : null))
            .Select(id => Guid.TryParse(id, out var guid) ? guid : Guid.Empty)
            .Where(id => id != Guid.Empty)
            .Distinct()
            .ToList();
        var described = ids.Count == 0
            ? []
            : (await _library.DescribeAsync(key.User, ids, cancellationToken).ConfigureAwait(false)).ToDictionary(item => item.Id);
        BaseItemDto? Described(string? id) => Guid.TryParse(id, out var guid) ? described.GetValueOrDefault(guid) : null;
        var rows = page.Rows.Select(row => new HomeRowAnswer(
            row.Id,
            row.Kind.ToString(),
            row.Name,
            row.Reason?.ToString(),
            row.Kind == HomeRowKind.Collection ? Described(row.ItemId) : null,
            [.. row.Titles.Select(title => title.IsOnServer
                    ? Described(title.Id) is { } item ? new HomeRowEntry(item, null, null, title.HasNewSeason ? true : null) : null
                    : title.Seerr is { } seerr ? new HomeRowEntry(null, seerr.GetRawText(), title.IsShow ? "Show" : "Movie") : null)
                .OfType<HomeRowEntry>()]));
        return new HomeRowsAnswer([.. rows], page.HasMore);
    }

    /// <summary>Makes every row stale that has what <paramref name="user"/> watched in it, and makes them again once
    /// what they watched has stayed as it is for <see cref="WatchingQuiet"/>.</summary>
    /// <param name="user">Who.</param>
    internal void Watched(Guid user)
    {
        foreach (var (key, entry) in _entries)
        {
            if (key.User == user)
            {
                lock (entry)
                {
                    entry.Version += 1;
                }
            }
        }

        lock (_quietLock)
        {
            if (!_watchingQuiet.TryGetValue(user, out var quiet))
            {
                quiet = new Quiet(this, WatchingQuiet, () =>
                {
                    lock (_quietLock)
                    {
                        _watchingQuiet.Remove(user);
                    }

                    MakeAgainAhead(key => key.User == user);
                });
                _watchingQuiet[user] = quiet;
            }

            quiet.Poke();
        }
    }

    /// <summary>Makes everyone's rows stale, as the library changed, and makes them again once it has stayed as it is
    /// for <see cref="LibraryQuiet"/>.</summary>
    internal void LibraryChanged()
    {
        MakeAllStale();
        lock (_quietLock)
        {
            _libraryQuiet ??= new Quiet(this, LibraryQuiet, () =>
            {
                lock (_quietLock)
                {
                    _libraryQuiet = null;
                }

                MakeAgainAhead(_ => true);
            });
            _libraryQuiet.Poke();
        }
    }

    /// <summary>Makes everyone's rows again now, as the daily task does: those of everyone who asked within
    /// <see cref="ForgetAfter"/>, forgetting the rest.</summary>
    /// <param name="cancellationToken">Stops waiting; the rows go on being made.</param>
    /// <returns>A task that ends once each has its first page.</returns>
    internal async Task MakeAllAgainAsync(CancellationToken cancellationToken)
    {
        MakeAllStale();
        var loads = MakeAgainAhead(_ => true);
        foreach (var load in loads)
        {
            try
            {
                await load.FirstPage.WaitAsync(cancellationToken).ConfigureAwait(false);
            }
            catch (Exception exception) when (exception is not OperationCanceledException)
            {
                _logger.LogWarning(exception, "Couldn't make someone's Home rows again");
            }
        }
    }

    /// <inheritdoc/>
    public void Dispose()
    {
        _shutdown.Cancel();
        _shutdown.Dispose();
        lock (_quietLock)
        {
            _libraryQuiet?.Dispose();
            foreach (var quiet in _watchingQuiet.Values)
            {
                quiet.Dispose();
            }
        }
    }

    private async Task<HomeRowsPage> ReadAsync(HomeRowsKey key, int startIndex, int limit, Reading reading, Guid? visit, CancellationToken cancellationToken)
    {
        var entry = _entries.GetOrAdd(key, _ => new Entry());
        var now = _time.GetUtcNow();
        var isWeb = reading is Reading.StartsWebVisit or Reading.GoesOnWebVisit;
        var pinsWebVisit = false;
        HomeRowsLoad load;
        HomeRowsLoad? waitFor = null;
        lock (entry)
        {
            entry.LastAsked = now;
            if (entry.WebLoad is { } pinned
                && (reading == Reading.GoesOnWebVisit || (reading == Reading.StartsWebVisit && visit is not null && visit == entry.WebVisit)))
            {
                load = pinned;
            }
            else if (isWeb)
            {
                // The newest rows made, without changing the rows the app's next pages come from.
                pinsWebVisit = true;
                var newest = entry.Next is { FirstPage.IsCompletedSuccessfully: true } ready ? ready : entry.Current;
                if (newest is null)
                {
                    entry.Current = Start(key, entry);
                    newest = entry.Current;
                }
                else if (IsStale(newest, entry, now))
                {
                    if (entry.Next is not { } next || next.Version != entry.Version)
                    {
                        entry.Next = StartAhead(key, entry);
                    }

                    waitFor = entry.Next;
                }

                load = newest;
            }
            else
            {
                var startsHome = reading == Reading.StartsHome;
                if (startsHome && entry.Next is { FirstPage.IsCompletedSuccessfully: true } ready)
                {
                    entry.Current = ready;
                    entry.Next = null;
                }

                if (entry.Current is null)
                {
                    entry.Current = Start(key, entry);
                }
                else if (startsHome && IsStale(entry.Current, entry, now))
                {
                    if (entry.Next is not { } next || next.Version != entry.Version)
                    {
                        entry.Next = StartAhead(key, entry);
                    }

                    waitFor = entry.Next;
                }

                load = entry.Current;
            }
        }

        if (waitFor is not null && await FinishesWithin(waitFor.FirstPage, FreshWait, cancellationToken).ConfigureAwait(false))
        {
            lock (entry)
            {
                if (isWeb)
                {
                    load = waitFor;
                }
                else
                {
                    if (entry.Next == waitFor)
                    {
                        entry.Current = waitFor;
                        entry.Next = null;
                    }

                    load = entry.Current!;
                }
            }
        }

        if (pinsWebVisit)
        {
            lock (entry)
            {
                entry.WebLoad = load;
                entry.WebVisit = visit;
            }
        }

        var page = await load.PageAsync(startIndex, Math.Clamp(limit, 0, MaximumLimit), cancellationToken).ConfigureAwait(false);
        if (!isWeb)
        {
            // The next page is made meanwhile, so it's there as focus comes near. The web shows only as many rows as it
            // asks for at the start of a visit.
            _ = PlaceQuietly(load, startIndex + limit + HomeRowPlacement.GroupLead);
        }

        return page;
    }

    private static async Task<bool> FinishesWithin(Task task, TimeSpan wait, CancellationToken cancellationToken)
    {
        try
        {
            await task.WaitAsync(wait, cancellationToken).ConfigureAwait(false);
            return true;
        }
        catch (TimeoutException)
        {
            return false;
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !cancellationToken.IsCancellationRequested)
        {
            return false;
        }
    }

    private bool IsStale(HomeRowsLoad load, Entry entry, DateTimeOffset now) =>
        load.Version != entry.Version
            || now - load.MadeAt >= MaximumAge
            || (!load.IsComplete && now - load.MadeAt >= IncompleteAge);

    private void MakeAllStale()
    {
        foreach (var entry in _entries.Values)
        {
            lock (entry)
            {
                entry.Version += 1;
            }
        }
    }

    /// <summary>Starts making again the stale rows of those <paramref name="matching"/>, forgetting those who haven't
    /// asked within <see cref="ForgetAfter"/>.</summary>
    private List<HomeRowsLoad> MakeAgainAhead(Func<HomeRowsKey, bool> matching)
    {
        var now = _time.GetUtcNow();
        var loads = new List<HomeRowsLoad>();
        foreach (var (key, entry) in _entries)
        {
            if (!matching(key))
            {
                continue;
            }

            lock (entry)
            {
                if (now - entry.LastAsked >= ForgetAfter)
                {
                    _entries.TryRemove(new KeyValuePair<HomeRowsKey, Entry>(key, entry));
                    continue;
                }

                if (entry.Current is { } current && !IsStale(current, entry, now))
                {
                    continue;
                }

                if (entry.Next is { } next && next.Version == entry.Version)
                {
                    loads.Add(next);
                    continue;
                }

                entry.Next = StartAhead(key, entry);
                loads.Add(entry.Next);
            }
        }

        return loads;
    }

    /// <summary>A new load of <paramref name="key"/>'s rows, which places its rows as it's asked.</summary>
    private HomeRowsLoad Start(HomeRowsKey key, Entry entry)
    {
        var now = _time.GetUtcNow();
        var maker = new HomeRowMaker(_library, key.UsesSeerr ? _seerr : null, token => SeerrContextAsync(key, now, token), key.User, now, _shutdown.Token);
        return new HomeRowsLoad(maker, now, entry.Version);
    }

    /// <summary>A new load of <paramref name="key"/>'s rows that places its first page now.</summary>
    private HomeRowsLoad StartAhead(HomeRowsKey key, Entry entry)
    {
        var load = Start(key, entry);
        _ = PlaceQuietly(load, FirstPageCount + HomeRowPlacement.GroupLead);
        return load;
    }

    private async Task PlaceQuietly(HomeRowsLoad load, int count)
    {
        try
        {
            await load.PlaceAsync(count, _shutdown.Token).ConfigureAwait(false);
        }
        catch (OperationCanceledException) when (_shutdown.IsCancellationRequested)
        {
        }
        catch (Exception exception)
        {
            _logger.LogWarning(exception, "Couldn't make Home's rows");
        }
    }

    /// <summary>Who <paramref name="key"/>'s person is on Seerr, and what's on the server, for asking Seerr: null if
    /// the server has no Seerr, they have no account there, or Seerr couldn't say.</summary>
    private async Task<HomeSeerrContext?> SeerrContextAsync(HomeRowsKey key, DateTimeOffset now, CancellationToken cancellationToken)
    {
        if (!_hasSeerr())
        {
            return null;
        }

        try
        {
            var account = _seerrAccount(key.User, cancellationToken);
            var movies = _library.MovieTmdbIdsAsync(key.User, cancellationToken);
            var shows = _library.ShowTmdbIdsAsync(key.User, cancellationToken);
            if (await account.ConfigureAwait(false) is not { } id)
            {
                return null;
            }

            return new HomeSeerrContext(id, key.HidesAdultContent, await movies.ConfigureAwait(false), await shows.ConfigureAwait(false), now);
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !cancellationToken.IsCancellationRequested)
        {
            _logger.LogDebug(exception, "Couldn't ask Seerr for Home's rows");
            return null;
        }
    }

    /// <summary>Someone's rows: those the last first page came from, and those being made to take their place.</summary>
    private sealed class Entry
    {
        public HomeRowsLoad? Current { get; set; }

        public HomeRowsLoad? Next { get; set; }

        public DateTimeOffset LastAsked { get; set; }

        /// <summary>Gets or sets how many times their rows have gone stale: a load started before the last is stale.</summary>
        public long Version { get; set; }

        /// <summary>Gets or sets the rows the web's last visit of Home came from (<see cref="StartWebVisitAsync"/>).</summary>
        public HomeRowsLoad? WebLoad { get; set; }

        /// <summary>Gets or sets that visit, by its page hash, if it had one.</summary>
        public Guid? WebVisit { get; set; }
    }

    /// <summary>How rows are read: the app's first page or its next ones, or the web's.</summary>
    private enum Reading
    {
        /// <summary>The app's first page, the start of a Home.</summary>
        StartsHome,

        /// <summary>The app's next pages, from the load its first page came from.</summary>
        GoesOn,

        /// <summary>A visit of the web's Home, or its next page of sections.</summary>
        StartsWebVisit,

        /// <summary>A row's content or the script's Seerr titles, from the web's last visit.</summary>
        GoesOnWebVisit,
    }

    /// <summary>Runs something once changes have stopped for a while, or at most <see cref="LongestQuiet"/> after the
    /// first.</summary>
    private sealed class Quiet : IDisposable
    {
        private readonly HomeRowsService _service;
        private readonly TimeSpan _wait;
        private readonly Action _action;
        private readonly DateTimeOffset _first;
        private readonly ITimer _timer;

        public Quiet(HomeRowsService service, TimeSpan wait, Action action)
        {
            _service = service;
            _wait = wait;
            _action = action;
            _first = service._time.GetUtcNow();
            _timer = service._time.CreateTimer(_ => Run(), null, Timeout.InfiniteTimeSpan, Timeout.InfiniteTimeSpan);
        }

        public void Poke()
        {
            var longest = _first + LongestQuiet - _service._time.GetUtcNow();
            _timer.Change(longest < _wait ? (longest > TimeSpan.Zero ? longest : TimeSpan.Zero) : _wait, Timeout.InfiniteTimeSpan);
        }

        public void Dispose() => _timer.Dispose();

        private void Run()
        {
            _timer.Dispose();
            try
            {
                _action();
            }
            catch (Exception exception)
            {
                _service._logger.LogWarning(exception, "Couldn't make Home's rows again");
            }
        }
    }
}
