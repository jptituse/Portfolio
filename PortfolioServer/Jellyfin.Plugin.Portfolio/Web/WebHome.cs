using System.Globalization;
using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Home;
using MediaBrowser.Model.Dto;
using MediaBrowser.Model.Querying;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Web;

/// <summary>What the admin has chosen for the web's Home.</summary>
/// <param name="IsOn">Whether Portfolio's rows show on Jellyfin's web Home: the plugin makes Home's rows, and the admin
/// has them shown there.</param>
/// <param name="ShowsSeerr">Whether Seerr's titles show among them, to request.</param>
internal sealed record WebHomeSettings(bool IsOn, bool ShowsSeerr)
{
    /// <summary>Gets the settings as the admin has them.</summary>
    public static WebHomeSettings Current => Plugin.Instance?.Configuration is { } configuration
        ? new(configuration.MakesHomeRows && configuration.ShowsHomeRowsOnWeb, configuration.ShowsSeerrOnWeb)
        : new(false, false);
}

/// <summary>Where showing the rows on the web's Home has got to, for the admin's page.</summary>
public enum WebHomeStatus
{
    /// <summary>The admin hasn't turned it on.</summary>
    Off,

    /// <summary>The rows are among Home Screen Sections' sections.</summary>
    Shown,

    /// <summary>Home Screen Sections isn't installed.</summary>
    NeedsHomeScreenSections,

    /// <summary>Home Screen Sections is installed but turned off in its settings, so the web's Home is Jellyfin's
    /// own.</summary>
    HomeScreenSectionsOff,

    /// <summary>File Transformation isn't installed, which Home Screen Sections needs to draw anything, and which puts
    /// Portfolio's script in the web client.</summary>
    NeedsFileTransformation,

    /// <summary>Home Screen Sections didn't take the rows, as a version that registers sections otherwise wouldn't.</summary>
    Failed,
}

/// <summary>What <c>GET /Portfolio/Home/WebRows</c> answers: the rows of the web's last visit that have Seerr's titles
/// in them, for Portfolio's script to lay those among the server's items Home Screen Sections draws.</summary>
/// <param name="Rows">Those rows.</param>
public sealed record WebHomeAnswer(IReadOnlyList<WebHomeRow> Rows);

/// <summary>One of the web's rows with Seerr's titles in it.</summary>
/// <param name="Slot">Its place, from 1, which its section is named by (<see cref="WebHome.SectionId"/>).</param>
/// <param name="Titles">All its titles, in order.</param>
public sealed record WebHomeRow(int Slot, IReadOnlyList<WebHomeTitle> Titles);

/// <summary>A title in one of the web's rows: the server's item, by its identifier as the web client has it, or one of
/// Seerr's.</summary>
/// <param name="ItemId">The server's item's identifier, in the form the server's API writes it.</param>
/// <param name="Seerr">Seerr's title.</param>
public sealed record WebHomeTitle(string? ItemId, WebSeerrTitle? Seerr);

/// <summary>A title beyond the server, as Portfolio's script draws and requests it.</summary>
/// <param name="Kind"><c>movie</c> or <c>tv</c>, as Seerr names them.</param>
/// <param name="TmdbId">Its ID on TMDb, which Seerr requests it by.</param>
/// <param name="Name">Its title.</param>
/// <param name="Year">The year it came out or first aired.</param>
/// <param name="PosterPath">Its poster's path on TMDb's image server.</param>
/// <param name="BackdropPath">Its backdrop's path there.</param>
/// <param name="Overview">What it's about.</param>
/// <param name="Status">Where Seerr has got to with it (Seerr's <c>MediaStatus</c>: 2 pending, 3 processing, 4 partly
/// there), if it has a record of it.</param>
public sealed record WebSeerrTitle(string Kind, int TmdbId, string Name, int? Year, string? PosterPath, string? BackdropPath, string? Overview, int? Status);

/// <summary>
/// Portfolio's Home rows on Jellyfin's web Home, through the Home Screen Sections plugin (HSS; the owner's call, plan
/// A): HSS draws each row as a section of its own with the server's items, and Portfolio's script lays Seerr's titles
/// among them. HSS's sections from other plugins each have one title for everyone, so the rows are
/// <see cref="SlotCount"/> sections in a row, one for each place, and the server titles each for whoever asks
/// (<see cref="WebHomeFilter"/>).
/// </summary>
internal static class WebHome
{
    /// <summary>How many of someone's rows show on the web's Home, mine.</summary>
    internal const int SlotCount = 20;

    /// <summary>What each section's identifier starts with: HSS names each section's element by its identifier, which
    /// must start with a letter to be a CSS class.</summary>
    internal const string SectionPrefix = "PortfolioHomeRow";

    /// <summary>The order HSS's settings give the first section, the rest following it, so they come after the sections
    /// the admin has placed and before those HSS puts last (999), mine.</summary>
    internal const int FirstOrderIndex = 900;

    /// <summary>The path Portfolio's script is served at, under the server's own.</summary>
    internal const string ScriptPath = "Portfolio/Web/HomeRows.js";

    /// <summary>
    /// The web client's page, as File Transformation is told which file to put the script in: the regex it searches
    /// each path under <c>/web/</c> for (without its leading slash, <c>index.html</c> for <c>/web/</c> itself), unanchored
    /// unless the pattern is, read from its <c>WebFileTransformationService</c> and <c>FileTransformationMiddleware</c>.
    /// Anchored, so it's the page alone: <c>index.html</c> as it was also matched the web client's chunks drawn from its
    /// own <c>index.html</c>, such as an item's page's (<c>itemDetails-index-html.….chunk.js</c>), and the script went
    /// on the end of their JavaScript, so those pages didn't load.
    /// </summary>
    internal const string PagePattern = @"^index\.html$";

    /// <summary>How long the list of sections waits for the rows' titles, mine: past it, the rows show untitled.</summary>
    internal static readonly TimeSpan TitlesWait = TimeSpan.FromSeconds(10);

    /// <summary>How long a row's content waits for the rows, mine: HSS asks for it synchronously.</summary>
    internal static readonly TimeSpan ResultsWait = TimeSpan.FromSeconds(20);

    /// <summary>Gets or sets everyone's Home rows, as the plugin's services made them: HSS makes
    /// <see cref="HomeScreenSectionRows"/> from its own services, which aren't the plugin's.</summary>
    internal static HomeRowsService? Rows { get; set; }

    /// <summary>Gets or sets the logger <see cref="HomeScreenSectionRows"/> writes to.</summary>
    internal static ILogger? Logger { get; set; }

    /// <summary>Gets or sets where showing the rows has got to.</summary>
    internal static WebHomeStatus Status { get; set; } = WebHomeStatus.Off;

    /// <summary>Gets or sets the server's own path, such as <c>/jellyfin</c>, else empty, which the script's path in the
    /// web client's page starts with.</summary>
    internal static string BasePath { get; set; } = string.Empty;

    /// <summary>The identifier of the section of the row at <paramref name="slot"/>.</summary>
    /// <param name="slot">The row's place, from 1.</param>
    /// <returns>The section's identifier.</returns>
    internal static string SectionId(int slot) => SectionPrefix + slot.ToString("D2", CultureInfo.InvariantCulture);

    /// <summary>The place of the row a section of Portfolio's has, from 1, else none.</summary>
    /// <param name="section">The section's identifier.</param>
    /// <returns>The place.</returns>
    internal static int? SlotOf(string? section) =>
        section is not null
            && section.StartsWith(SectionPrefix, StringComparison.Ordinal)
            && int.TryParse(section.AsSpan(SectionPrefix.Length), NumberStyles.None, CultureInfo.InvariantCulture, out var slot)
            && slot is >= 1 and <= SlotCount
            && section == SectionId(slot)
                ? slot
                : null;

    /// <summary>What HSS's settings call the section of the row at <paramref name="slot"/>, which no one else sees: the
    /// server titles each row for whoever asks.</summary>
    /// <param name="slot">The row's place, from 1.</param>
    /// <returns>Its name in HSS's settings.</returns>
    internal static string SectionName(int slot) => $"Portfolio: Home row {slot.ToString(CultureInfo.InvariantCulture)}";

    /// <summary>Whose rows, and how, for the web: Seerr's titles while the server has a Seerr and the admin shows them,
    /// and adult content among them always left out, as the web has no setting for it (mine).</summary>
    /// <param name="user">Who.</param>
    /// <param name="hasSeerr">Whether the server has a Seerr.</param>
    /// <param name="showsSeerr">Whether the admin shows Seerr's titles on the web.</param>
    /// <returns>The key.</returns>
    internal static HomeRowsKey Key(Guid user, bool hasSeerr, bool showsSeerr) => new(user, hasSeerr && showsSeerr, HidesAdultContent: true);

    /// <summary>
    /// A row's title, in English, as Portfolio's apps title it (the app's <c>HomeViewModel.title(of:)</c>): "We Think
    /// You'll Love These", "Because You Watched Arrival", "Latest Movies", "Science Fiction Movies". None where its
    /// name is missing.
    /// </summary>
    /// <param name="row">The row.</param>
    /// <returns>Its title.</returns>
    internal static string? Title(HomeRow row) => row.Kind switch
    {
        HomeRowKind.TailoredForYou => "We Think You'll Love These",
        HomeRowKind.TopMovies => "Top 10 Movies Today",
        HomeRowKind.TopShows => "Top 10 Shows Today",
        HomeRowKind.Recommendation or HomeRowKind.Person => row.Name is { } name
            ? row.Reason switch
            {
                HomeRowReason.Watched => $"Because You Watched {name}",
                HomeRowReason.Liked => $"Because You Liked {name}",
                HomeRowReason.DirectedBy => $"Directed by {name}",
                HomeRowReason.Starring => $"Starring {name}",
                _ => null,
            }
            : null,
        HomeRowKind.Latest => row.Name is { } name ? $"Latest {name}" : null,
        HomeRowKind.Favorites => "Your Favorites",
        HomeRowKind.GenreMovies => row.Name is { } name ? $"{name} Movies" : null,
        HomeRowKind.GenreShows => row.Name is { } name ? $"{name} Shows" : null,
        HomeRowKind.PopularMoviesToRequest => "Popular Movies to Request",
        HomeRowKind.PopularShowsToRequest => "Popular Shows to Request",
        HomeRowKind.PopularGenreMoviesToRequest => row.Name is { } name ? $"Popular {name} Movies to Request" : null,
        HomeRowKind.Collection => row.Name,
        _ => null,
    };

    /// <summary>Each row's title, by its place from 1.</summary>
    /// <param name="rows">The rows, in order.</param>
    /// <returns>Their titles.</returns>
    internal static Dictionary<int, string> Titles(IReadOnlyList<HomeRow> rows) =>
        rows.Take(SlotCount).Select((row, index) => (Slot: index + 1, Title: Title(row))).ToDictionary(pair => pair.Slot, pair => pair.Title ?? string.Empty);

    /// <summary>The rows with Seerr's titles in them, for the script, each with all its titles in order.</summary>
    /// <param name="rows">The rows, in order.</param>
    /// <returns>Those rows.</returns>
    internal static WebHomeAnswer Answer(IReadOnlyList<HomeRow> rows) => new(
    [
        .. rows.Take(SlotCount)
            .Select((row, index) => new WebHomeRow(index + 1, [.. row.Titles.Select(WebTitle).OfType<WebHomeTitle>()]))
            .Where(row => row.Titles.Any(title => title.Seerr is not null)),
    ]);

    /// <summary>
    /// The items of the row at <paramref name="slot"/> for <paramref name="user"/>, as HSS asks for a section's content:
    /// the server's alone, in order, from the web's last visit; none while the rows aren't shown on the web, or if they
    /// can't be had within <see cref="ResultsWait"/>.
    /// </summary>
    /// <param name="rows">Everyone's Home rows.</param>
    /// <param name="settings">The admin's choices.</param>
    /// <param name="user">Who, as HSS has checked.</param>
    /// <param name="additionalData">The section's additional data, its place.</param>
    /// <param name="logger">Where a failure is written.</param>
    /// <returns>The items.</returns>
    internal static QueryResult<BaseItemDto> Results(HomeRowsService? rows, WebHomeSettings settings, Guid user, string? additionalData, ILogger? logger)
    {
        if (rows is null
            || !settings.IsOn
            || user == Guid.Empty
            || !int.TryParse(additionalData, NumberStyles.None, CultureInfo.InvariantCulture, out var slot)
            || slot is < 1 or > SlotCount)
        {
            return new QueryResult<BaseItemDto>(Array.Empty<BaseItemDto>());
        }

        try
        {
            using var wait = new CancellationTokenSource(ResultsWait);
            // HSS asks synchronously, on a thread of the server's own, with nothing to return to.
            var items = rows.WebRowItemsAsync(Key(user, rows.HasSeerr, settings.ShowsSeerr), slot - 1, wait.Token).GetAwaiter().GetResult();
            return new QueryResult<BaseItemDto>(items);
        }
        catch (Exception exception)
        {
            logger?.LogWarning(exception, "Couldn't give Home Screen Sections row {Slot} of someone's Home", slot);
            return new QueryResult<BaseItemDto>(Array.Empty<BaseItemDto>());
        }
    }

    /// <summary>The web client's page with Portfolio's script in it, once, before the end of its head, deferred as the
    /// web client's own scripts are, so it's running before Home is drawn. A file without a head comes back as it was.</summary>
    /// <param name="page">The page, <c>index.html</c>.</param>
    /// <param name="basePath">The server's own path, such as <c>/jellyfin</c>, else empty.</param>
    /// <param name="version">The plugin's version, so a browser takes a new script with a new plugin.</param>
    /// <returns>The page with the script.</returns>
    internal static string WithScript(string page, string basePath, string version)
    {
        if (page.Contains(ScriptPath, StringComparison.Ordinal))
        {
            return page;
        }

        // A file without a head isn't the page, and is left as it is: added to the end of one, the script broke it.
        var head = page.LastIndexOf("</head>", StringComparison.OrdinalIgnoreCase);
        if (head < 0)
        {
            return page;
        }

        var script = $"<script plugin=\"Portfolio\" defer=\"defer\" src=\"{basePath}/{ScriptPath}?v={Uri.EscapeDataString(version)}\"></script>";
        return page.Insert(head, script);
    }

    /// <summary>The server's own path as its network settings have it (<c>BaseUrl</c>), such as <c>/jellyfin</c>, else
    /// empty.</summary>
    /// <param name="baseUrl">The setting.</param>
    /// <returns>The path.</returns>
    internal static string PathOf(string? baseUrl) =>
        string.IsNullOrWhiteSpace(baseUrl) ? string.Empty : "/" + baseUrl.Trim().Trim('/');

    private static WebHomeTitle? WebTitle(HomeTitle title)
    {
        if (title.IsOnServer)
        {
            return Guid.TryParse(title.Id, out var id) ? new WebHomeTitle(id.ToString("N", CultureInfo.InvariantCulture), null) : null;
        }

        return title.Seerr is { } seerr && SeerrTitle(seerr, title.IsShow) is { } described ? new WebHomeTitle(null, described) : null;
    }

    /// <summary>What the script needs of Seerr's description of a title: a movie's <c>MovieResult</c> or a show's
    /// <c>TvResult</c>. None without an ID or a name.</summary>
    /// <param name="seerr">Seerr's description.</param>
    /// <param name="isShow">Whether it's a show.</param>
    /// <returns>The title.</returns>
    internal static WebSeerrTitle? SeerrTitle(JsonElement seerr, bool isShow)
    {
        if (seerr.ValueKind != JsonValueKind.Object
            || !seerr.TryGetProperty("id", out var idElement)
            || !idElement.TryGetInt32(out var id)
            || String(seerr, isShow ? "name" : "title") is not { Length: > 0 } name)
        {
            return null;
        }

        var date = String(seerr, isShow ? "firstAirDate" : "releaseDate");
        int? year = date is { Length: >= 4 } && int.TryParse(date.AsSpan(0, 4), NumberStyles.None, CultureInfo.InvariantCulture, out var parsed) ? parsed : null;
        int? status = seerr.TryGetProperty("mediaInfo", out var media)
            && media.ValueKind == JsonValueKind.Object
            && media.TryGetProperty("status", out var statusElement)
            && statusElement.TryGetInt32(out var value)
                ? value
                : null;
        return new WebSeerrTitle(
            isShow ? "tv" : "movie",
            id,
            name,
            year,
            String(seerr, "posterPath"),
            String(seerr, "backdropPath"),
            String(seerr, "overview"),
            status);
    }

    private static string? String(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;
}
