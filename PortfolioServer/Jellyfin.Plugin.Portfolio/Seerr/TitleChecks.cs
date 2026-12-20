using System.Collections.Concurrent;
using System.Globalization;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Seerr;

/// <summary>A movie or a show on TMDb, which numbers the two apart.</summary>
internal enum TitleKind
{
    /// <summary>A movie.</summary>
    Movie,

    /// <summary>A show.</summary>
    Show,
}

/// <summary>A title on TMDb, by its kind and its ID there.</summary>
/// <param name="Kind">Its kind.</param>
/// <param name="TmdbId">Its ID on TMDb.</param>
internal readonly record struct TitleKey(TitleKind Kind, int TmdbId);

/// <summary>What the plugin says of a title for the apps: whether it's adult content, and whether a movie is out
/// to watch at home. Null where it couldn't find out, which the apps ask again later.</summary>
/// <param name="Kind"><c>Movie</c> or <c>Show</c>.</param>
/// <param name="TmdbId">Its ID on TMDb.</param>
/// <param name="IsAdultContent">Whether it's adult content (<see cref="TitleFacts.IsAdultContent"/>).</param>
/// <param name="IsOutAtHome">Whether a movie is out to watch at home now (<see cref="TitleFacts.IsOutAtHome"/>);
/// null for a show.</param>
/// <param name="HomeReleaseDate">A movie's first digital or disc release, in any country, if TMDb lists one.</param>
public sealed record TitleCheck(string Kind, int TmdbId, bool? IsAdultContent, bool? IsOutAtHome, DateTimeOffset? HomeReleaseDate);

/// <summary>
/// What a title's details on Seerr (<c>/movie/{id}</c>, <c>/tv/{id}</c>, Seerr 3.5.2's <c>mapMovieDetails</c> and
/// <c>mapTvDetails</c>) say of it, as far as the checks need: whether TMDb marks it adult, whether its words or
/// TMDb's keywords for it are adult content's (<see cref="AdultContent"/>), how it's rated, and when a movie came
/// out.
/// </summary>
/// <param name="Kind">Its kind.</param>
/// <param name="IsMarkedAdult">Whether TMDb marks it adult: only movies are marked.</param>
/// <param name="HasAdultWords">Whether its name, overview or original title has one of the keywords.</param>
/// <param name="HasAdultKeywords">Whether one of TMDb's keywords for it marks it adult content.</param>
/// <param name="VoteAverage">TMDb's community rating, out of 10.</param>
/// <param name="VoteCount">How many gave it.</param>
/// <param name="FirstRelease">When a movie first came out, as midnight UTC on that day.</param>
/// <param name="HomeRelease">A movie's first digital or disc release, in any country.</param>
internal sealed record TitleFacts(
    TitleKind Kind,
    bool IsMarkedAdult,
    bool HasAdultWords,
    bool HasAdultKeywords,
    double? VoteAverage,
    int? VoteCount,
    DateTimeOffset? FirstRelease,
    DateTimeOffset? HomeRelease)
{
    /// <summary>How many must have rated a title for the checks to trust it, the app's
    /// (<c>WeightedRating.trustedVotes</c>).</summary>
    internal const int TrustedVotes = 500;

    /// <summary>The least weighted rating of a title the checks trust (<c>WeightedRating.trustedRating</c>).</summary>
    internal const double TrustedRating = 6;

    /// <summary>What a title nobody has rated counts as (<c>WeightedRating.priorRating</c>).</summary>
    internal const double PriorRating = 4;

    /// <summary>How many people's votes <see cref="PriorRating"/> counts as (<c>WeightedRating.priorVotes</c>).</summary>
    internal const double PriorVotes = 50;

    /// <summary>How long after a movie first comes out it counts as out at home without its digital or disc
    /// release, the app's (<c>MovieRequests.homeReleaseWait</c>).</summary>
    internal const int HomeReleaseWaitMonths = 6;

    /// <summary>TMDb's release types for a digital and a disc release.</summary>
    private const int Digital = 4;
    private const int Physical = 5;

    /// <summary>
    /// Whether it's adult content: TMDb marks it adult, or, unless it's rated well by many
    /// (<see cref="IsTrusted"/>), its words or TMDb's keywords are adult content's, as the app decides it
    /// (<c>MovieRequests.hides</c>).
    /// </summary>
    internal bool IsAdultContent => IsMarkedAdult || (!IsTrusted && (HasAdultWords || HasAdultKeywords));

    /// <summary>
    /// Whether it's rated well by so many that it's taken for a real title whatever its words or keywords say: at
    /// least <see cref="TrustedVotes"/> people, its rating weighed by how many gave it (a Bayesian average, as
    /// <c>WeightedRating</c> weighs it) at least <see cref="TrustedRating"/>.
    /// </summary>
    internal bool IsTrusted
    {
        get
        {
            if (VoteCount is not { } count || count < TrustedVotes || VoteAverage is not { } average)
            {
                return false;
            }

            return ((count * average) + (PriorVotes * PriorRating)) / (count + PriorVotes) >= TrustedRating;
        }
    }

    /// <summary>
    /// Whether a movie is out to watch at home <paramref name="now"/>, as the app decides it
    /// (<c>MovieRequests.released</c>): out more than <see cref="HomeReleaseWaitMonths"/> months ago, or since,
    /// with a digital or disc release by now. Not with no release date, or one still to come. Null for a show.
    /// </summary>
    /// <param name="now">Now.</param>
    /// <returns>Whether it's out.</returns>
    internal bool? IsOutAtHome(DateTimeOffset now)
    {
        if (Kind != TitleKind.Movie)
        {
            return null;
        }

        if (FirstRelease is not { } first || first > now)
        {
            return false;
        }

        return first.AddMonths(HomeReleaseWaitMonths) < now || HomeRelease <= now;
    }

    /// <summary>What a title's details on Seerr say of it.</summary>
    /// <param name="kind">Its kind.</param>
    /// <param name="details">Its details.</param>
    /// <returns>What they say.</returns>
    internal static TitleFacts From(TitleKind kind, SeerrTitleDetails details)
    {
        var text = AdultContent.Text(details.Title ?? details.Name, details.OriginalTitle ?? details.OriginalName, details.Overview);
        var keywords = (details.Keywords ?? []).Select(keyword => keyword.Name).OfType<string>();
        var homeRelease = (details.Releases?.Results ?? [])
            .SelectMany(country => country.ReleaseDates ?? [])
            .Where(release => release.Type is Digital or Physical)
            .Select(release => Moment(release.ReleaseDate))
            .Where(moment => moment is not null)
            .Min();
        return new TitleFacts(
            kind,
            details.Adult == true,
            AdultContent.Matches(text),
            AdultContent.MarksAdultContent(keywords),
            details.VoteAverage,
            details.VoteCount,
            kind == TitleKind.Movie ? Moment(details.ReleaseDate) : null,
            kind == TitleKind.Movie ? homeRelease : null);
    }

    /// <summary>A TMDb date, "2008-07-16", as midnight UTC on that day, or a moment, "2020-07-15T00:00:00.000Z".</summary>
    private static DateTimeOffset? Moment(string? date)
    {
        if (string.IsNullOrEmpty(date))
        {
            return null;
        }

        if (date.Length > 10 && DateTimeOffset.TryParse(date, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal, out var moment))
        {
            return moment;
        }

        return DateOnly.TryParseExact(date[..Math.Min(10, date.Length)], "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var day)
            ? new DateTimeOffset(day.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero)
            : null;
    }
}

/// <summary>A title's details as Seerr answers <c>/movie/{id}</c> and <c>/tv/{id}</c>, as far as the checks read
/// them.</summary>
internal sealed record SeerrTitleDetails(
    [property: JsonPropertyName("adult")] bool? Adult,
    [property: JsonPropertyName("title")] string? Title,
    [property: JsonPropertyName("name")] string? Name,
    [property: JsonPropertyName("originalTitle")] string? OriginalTitle,
    [property: JsonPropertyName("originalName")] string? OriginalName,
    [property: JsonPropertyName("overview")] string? Overview,
    [property: JsonPropertyName("voteAverage")] double? VoteAverage,
    [property: JsonPropertyName("voteCount")] int? VoteCount,
    [property: JsonPropertyName("releaseDate")] string? ReleaseDate,
    [property: JsonPropertyName("keywords")] SeerrKeyword[]? Keywords,
    [property: JsonPropertyName("releases")] SeerrReleases? Releases);

/// <summary>One of TMDb's keywords for a title.</summary>
internal sealed record SeerrKeyword([property: JsonPropertyName("name")] string? Name);

/// <summary>TMDb's <c>release_dates</c>, which Seerr passes on as a movie's <c>releases</c>.</summary>
internal sealed record SeerrReleases([property: JsonPropertyName("results")] SeerrCountryReleases[]? Results);

/// <summary>A country's releases of a movie.</summary>
internal sealed record SeerrCountryReleases([property: JsonPropertyName("release_dates")] SeerrRelease[]? ReleaseDates);

/// <summary>A release of a movie: its type (TMDb's 1 Premiere, 2 Theatrical (limited), 3 Theatrical, 4 Digital,
/// 5 Physical, 6 TV) and when.</summary>
internal sealed record SeerrRelease(
    [property: JsonPropertyName("type")] int? Type,
    [property: JsonPropertyName("release_date")] string? ReleaseDate);

/// <summary>
/// Whether titles beyond the server are adult content, and whether movies are out to watch at home, for
/// Portfolio's apps, as the app's own rules decide them (<see cref="AdultContent"/>, <see cref="TitleFacts"/>),
/// from each title's details on the Seerr set up for the server, which carry TMDb's keywords and release dates, so
/// the server needs no TMDb key. Each title is looked up once for everyone on the server and kept a while, so the
/// apps ask once a list rather than once a title.
/// </summary>
/// <remarks>
/// Its lookups read Seerr's details of a title with the API key alone, as Seerr's first user, its admin: they're
/// TMDb's, the same for everyone, and only what the checks say of them is passed on, never what Seerr keeps of
/// anyone's requests. Kept in memory only, so a server starting again looks each up again.
/// </remarks>
public class TitleChecks
{
    /// <summary>How long a title's facts are kept, mine: TMDb's keywords and releases change seldom, and nothing of
    /// TMDb's may be kept more than 6 months.</summary>
    internal static readonly TimeSpan FactsLifetime = TimeSpan.FromDays(7);

    /// <summary>How long a movie that isn't out at home yet is kept, mine, so its digital release shows within a
    /// day.</summary>
    internal static readonly TimeSpan NotOutLifetime = TimeSpan.FromDays(1);

    /// <summary>How long a title that couldn't be looked up waits to be asked again, mine.</summary>
    internal static readonly TimeSpan FailureLifetime = TimeSpan.FromMinutes(10);

    /// <summary>How long an app's ask waits for lookups, mine: those still going on come back unknown, and go on
    /// for the next ask.</summary>
    internal static readonly TimeSpan Wait = TimeSpan.FromSeconds(10);

    /// <summary>How many titles are looked up on Seerr at once, as the app asked TMDb (<c>keywordLookupWidth</c>).</summary>
    internal const int LookupWidth = 8;

    /// <summary>The most titles kept, mine: each is a few dozen bytes.</summary>
    internal const int MaximumKept = 100_000;

    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);

    private readonly SeerrConnection _seerr;
    private readonly TimeProvider _time;
    private readonly ILogger<TitleChecks> _logger;
    private readonly ConcurrentDictionary<TitleKey, Entry> _kept = new();
    private readonly SemaphoreSlim _lookups = new(LookupWidth, LookupWidth);

    /// <summary>Initializes a new instance of the <see cref="TitleChecks"/> class.</summary>
    /// <param name="seerr">The Seerr that goes with the server.</param>
    /// <param name="time">The clock.</param>
    /// <param name="logger">Its log.</param>
    public TitleChecks(SeerrConnection seerr, TimeProvider time, ILogger<TitleChecks> logger)
    {
        _seerr = seerr;
        _time = time;
        _logger = logger;
    }

    /// <summary>Gets how long an app's ask waits for lookups: <see cref="Wait"/>, unless a test says.</summary>
    internal TimeSpan WaitLimit { get; init; } = Wait;

    /// <summary>How many titles are kept now.</summary>
    internal int KeptCount => _kept.Count;

    /// <summary>
    /// What the plugin says of each of <paramref name="titles"/>, in their order: from what's kept, else looked up
    /// now, waiting at most <see cref="WaitLimit"/>. One that couldn't be looked up, or isn't yet, says nothing.
    /// </summary>
    /// <param name="titles">The titles.</param>
    /// <param name="cancellationToken">The app giving up: the lookups go on.</param>
    /// <returns>What's said of each.</returns>
    internal async Task<IReadOnlyList<TitleCheck>> CheckAsync(IReadOnlyList<TitleKey> titles, CancellationToken cancellationToken)
    {
        var now = _time.GetUtcNow();
        var lookups = titles.Distinct().ToDictionary(title => title, title => FactsOf(title, now));
        try
        {
            await Task.WhenAll(lookups.Values).WaitAsync(WaitLimit, TimeProvider.System, cancellationToken).ConfigureAwait(false);
        }
        catch (TimeoutException)
        {
            // Those still looked up say nothing this time.
        }

        now = _time.GetUtcNow();
        return [.. titles.Select(title =>
        {
            var lookup = lookups[title];
            var facts = lookup.IsCompletedSuccessfully ? lookup.Result : null;
            return new TitleCheck(
                title.Kind.ToString(),
                title.TmdbId,
                facts?.IsAdultContent,
                facts?.IsOutAtHome(now),
                facts?.HomeRelease);
        })];
    }

    private Task<TitleFacts?> FactsOf(TitleKey title, DateTimeOffset now)
    {
        var entry = _kept.AddOrUpdate(
            title,
            key => NewEntry(key, now),
            (key, kept) => IsStale(kept, now) ? NewEntry(key, now) : kept);
        if (_kept.Count > MaximumKept)
        {
            Trim(now);
        }

        return entry.Facts.Value;
    }

    private Entry NewEntry(TitleKey title, DateTimeOffset now) =>
        new(new Lazy<Task<TitleFacts?>>(() => LookUpAsync(title), LazyThreadSafetyMode.ExecutionAndPublication), now);

    /// <summary>Whether what's kept of a title is too old to stand: a lookup on its way never is.</summary>
    private static bool IsStale(Entry entry, DateTimeOffset now)
    {
        if (!entry.Facts.IsValueCreated || !entry.Facts.Value.IsCompleted)
        {
            return false;
        }

        var facts = entry.Facts.Value.IsCompletedSuccessfully ? entry.Facts.Value.Result : null;
        var lifetime = facts switch
        {
            null => FailureLifetime,
            _ when facts.IsOutAtHome(now) == false => NotOutLifetime,
            _ => FactsLifetime,
        };
        return now - entry.Asked >= lifetime;
    }

    /// <summary>Lets go of what's stale, then of the oldest, until a tenth of the room is free.</summary>
    private void Trim(DateTimeOffset now)
    {
        foreach (var (title, entry) in _kept)
        {
            if (IsStale(entry, now))
            {
                _kept.TryRemove(new KeyValuePair<TitleKey, Entry>(title, entry));
            }
        }

        var excess = _kept.Count - (MaximumKept * 9 / 10);
        if (excess > 0)
        {
            foreach (var (title, entry) in _kept.OrderBy(kept => kept.Value.Asked).Take(excess).ToList())
            {
                _kept.TryRemove(new KeyValuePair<TitleKey, Entry>(title, entry));
            }
        }
    }

    private async Task<TitleFacts?> LookUpAsync(TitleKey title)
    {
        await _lookups.WaitAsync().ConfigureAwait(false);
        try
        {
            var path = string.Create(CultureInfo.InvariantCulture, $"{(title.Kind == TitleKind.Movie ? "movie" : "tv")}/{title.TmdbId}");
            using var response = await _seerr.SendAsync(HttpMethod.Get, path, null, null, null, CancellationToken.None).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
            {
                _logger.LogDebug("Seerr answered HTTP {Status} for {Title}", (int)response.StatusCode, path);
                return null;
            }

            var details = await response.Content.ReadFromJsonAsync<SeerrTitleDetails>(JsonOptions).ConfigureAwait(false);
            return details is null ? null : TitleFacts.From(title.Kind, details);
        }
        catch (Exception exception) when (exception is SeerrUnavailableException or JsonException or HttpRequestException or TaskCanceledException)
        {
            _logger.LogDebug(exception, "Couldn't look {Kind} {Id} up on Seerr", title.Kind, title.TmdbId);
            return null;
        }
        catch (Exception exception) when (exception is not OutOfMemoryException)
        {
            // Says nothing of it, as any lookup that failed, rather than failing every ask with it in.
            _logger.LogWarning(exception, "Looking {Kind} {Id} up on Seerr failed", title.Kind, title.TmdbId);
            return null;
        }
        finally
        {
            _lookups.Release();
        }
    }

    /// <summary>A title kept: its lookup, started once it's first wanted, and when it was asked for.</summary>
    private sealed record Entry(Lazy<Task<TitleFacts?>> Facts, DateTimeOffset Asked);
}
