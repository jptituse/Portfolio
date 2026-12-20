using System.Collections.Concurrent;
using System.Globalization;
using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Seerr;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Seerr's lists for Home's rows, as the app asks Seerr for them (<c>MovieRequests</c> in PortfolioSharedUI, through
/// <c>SeerrClient</c>): today's Top 10s, movies like one, movies by someone, the most popular movies and shows to
/// request, and Seerr's movie genres by name. Each is asked through the plugin's own connection to Seerr, as the
/// person's Seerr account, so it comes in their language and region.
/// </summary>
/// <remarks>
/// <para>
/// Each leaves out what the app leaves out of it: what the person can see on the server, by TMDb ID (a Top 10 has
/// the server's own item in its place); what Seerr has on its own media server, has blocklisted or marks adult, or
/// has no poster for (<see cref="Listed.IsOffered"/>); a movie not out to watch at home, or a show that hasn't started
/// airing; and, while the person hides it, adult content: by the title's own words, as Seerr lists it to them, and
/// by what <see cref="TitleChecks"/> says of it, which reads TMDb's keywords. A title rated well by many is never
/// hidden (<see cref="TitleFacts.IsTrusted"/>), and one the checks couldn't say of is left out this time, as the app
/// leaves out one whose keywords TMDb couldn't give.
/// </para>
/// <para>
/// Seerr's routes and queries are the app's, which it checked against Seerr 3.5.2's source. Each page of a list is
/// kept for each account a while (<see cref="ListLifetime"/>), and Seerr's genres longer
/// (<see cref="GenresLifetime"/>), so Home's rows, which load again each time Home shows, don't ask Seerr each time.
/// What Seerr couldn't answer isn't kept, and is asked again next time.
/// </para>
/// </remarks>
internal sealed class HomeSeerr : IHomeSeerr
{
    /// <summary>How many pages past the first a list reads on while it hasn't enough, the app's
    /// (<c>MovieRequests.pagesAhead</c>).</summary>
    internal const int PagesAhead = 4;

    /// <summary>How many movies Seerr lists to a page of its lists to discover: TMDb's 20, all but the last page
    /// (the app's <c>SeerrClient.moviesPerPage</c>).</summary>
    internal const int MoviesPerPage = 20;

    /// <summary>The furthest page TMDb gives of a list: it turns away any further, and Seerr fails with it, though it
    /// may say a list has more (the app's <c>SeerrClient.lastPage</c>).</summary>
    internal const int LastPage = 500;

    /// <summary>The most answers kept, mine: a page of a list is some 20 KB, so they take at most about 20 MB.</summary>
    internal const int MaximumKept = 1_000;

    /// <summary>The kind of crew TMDb credits a director as, as the app reads a job (<c>creditKind</c>).</summary>
    private const string DirectorJob = "Director";

    /// <summary>How long a page of one of Seerr's lists is kept for an account, mine: what's trending and popular
    /// changes over a day, and Home asks for its rows again each time it shows.</summary>
    internal static readonly TimeSpan ListLifetime = TimeSpan.FromHours(1);

    /// <summary>How long Seerr's genres are kept for an account, mine: TMDb's genres seldom change.</summary>
    internal static readonly TimeSpan GenresLifetime = TimeSpan.FromDays(1);

    private readonly SeerrConnection _seerr;
    private readonly TitleChecks _checks;
    private readonly TimeProvider _time;
    private readonly ILogger<HomeSeerr> _logger;
    private readonly ConcurrentDictionary<(int Account, string Path), Entry> _kept = new();

    /// <summary>Initializes a new instance of the <see cref="HomeSeerr"/> class.</summary>
    /// <param name="seerr">The Seerr that goes with the server.</param>
    /// <param name="checks">What the plugin says of titles beyond the server.</param>
    /// <param name="time">The clock.</param>
    /// <param name="logger">Its log.</param>
    public HomeSeerr(SeerrConnection seerr, TitleChecks checks, TimeProvider time, ILogger<HomeSeerr> logger)
    {
        _seerr = seerr;
        _checks = checks;
        _time = time;
        _logger = logger;
    }

    /// <summary>What a movie's first release date says of whether it's out at home, as the app's
    /// <c>MovieRequests.ReleaseCheck</c>.</summary>
    private enum Release
    {
        /// <summary>None, or one still to come: not out anywhere, so not at home either.</summary>
        NotOut,

        /// <summary>Out more than <see cref="TitleFacts.HomeReleaseWaitMonths"/> months ago: out at home, as good
        /// as certainly.</summary>
        Out,

        /// <summary>Out lately: maybe only in theaters, which only its digital and disc releases tell.</summary>
        Recent,
    }

    /// <inheritdoc />
    public Task<IReadOnlyList<HomeTitle>?> TopMoviesAsync(HomeSeerrContext context, int limit, CancellationToken cancellationToken) =>
        TopAsync(context, TitleKind.Movie, limit, cancellationToken);

    /// <inheritdoc />
    public Task<IReadOnlyList<HomeTitle>?> TopShowsAsync(HomeSeerrContext context, int limit, CancellationToken cancellationToken) =>
        TopAsync(context, TitleKind.Show, limit, cancellationToken);

    /// <summary>
    /// Movies beyond the server like the one with this TMDb ID, as the app's <c>suggestions(like:limit:)</c>: TMDb's
    /// recommendations for it, then its similar movies (<c>/movie/{id}/recommendations</c>, <c>/similar</c>, the
    /// first page of each, together), each once, those Seerr would offer, leaving out what's on the server, then up
    /// to <paramref name="limit"/> of those out to watch at home, leaving out adult content while it's hidden. If
    /// one of the two lists fails, the other's are suggested; null if both do.
    /// </summary>
    /// <param name="context">Who it's for.</param>
    /// <param name="tmdbId">The movie's TMDb ID.</param>
    /// <param name="limit">The most to suggest.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>The movies, most alike first, or null if Seerr couldn't say.</returns>
    public async Task<IReadOnlyList<HomeTitle>?> SuggestionsLikeMovieAsync(HomeSeerrContext context, int tmdbId, int limit, CancellationToken cancellationToken)
    {
        var genres = Genres(context.Account, TitleKind.Movie);
        var lists = await Task.WhenAll(
                Ask(context.Account, Path($"movie/{tmdbId}/recommendations?page=1"), ListLifetime, ReadMovieResults),
                Ask(context.Account, Path($"movie/{tmdbId}/similar?page=1"), ListLifetime, ReadMovieResults))
            .WaitAsync(cancellationToken)
            .ConfigureAwait(false);
        if (lists.All(list => list is null))
        {
            return null;
        }

        var listedIds = new HashSet<int>();
        var suggested = lists.OfType<ListPage>()
            .SelectMany(list => list.Titles)
            .Where(movie => movie.IsOffered && listedIds.Add(movie.TmdbId));
        var released = await ReleasedAsync(context, LeavingOut(context.ServerMovies, suggested), limit, cancellationToken).ConfigureAwait(false);
        return Titles(released, await GenreNamesAsync(genres, cancellationToken).ConfigureAwait(false));
    }

    /// <summary>
    /// Movies beyond the server by someone, by their TMDb ID, as the app's <c>suggestions(by:as:limit:)</c>, through
    /// <c>SeerrClient.movies(creditedTo:as:)</c>: TMDb's credits for them (<c>/person/{id}/combined_credits</c>), those
    /// they're in for an actor, or whose job was "Director" for a director, movies only, those Seerr would offer,
    /// most popular first, each once, leaving out what's on the server, then up to <paramref name="limit"/> of
    /// those out to watch at home, leaving out adult content while it's hidden.
    /// </summary>
    /// <param name="context">Who it's for.</param>
    /// <param name="personTmdbId">Their TMDb ID.</param>
    /// <param name="kind">What they did on them.</param>
    /// <param name="limit">The most to suggest.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>The movies, or null if Seerr couldn't say.</returns>
    public async Task<IReadOnlyList<HomeTitle>?> SuggestionsByPersonAsync(HomeSeerrContext context, int personTmdbId, SeerrCreditKind kind, int limit, CancellationToken cancellationToken)
    {
        var genres = Genres(context.Account, TitleKind.Movie);
        var path = Path($"person/{personTmdbId}/combined_credits");
        if (await AskAsync(context.Account, path, ListLifetime, ReadCredits, cancellationToken).ConfigureAwait(false) is not { } credits)
        {
            return null;
        }

        var credited = kind == SeerrCreditKind.Actor ? credits.Cast : credits.Crew.Where(credit => credit.Job == DirectorJob);
        var listedIds = new HashSet<int>();

        // As the app sorts them: stably, so a movie credited twice keeps its first credit.
        var movies = credited
            .Where(credit => credit.Movie is { IsOffered: true })
            .OrderByDescending(credit => credit.Popularity ?? 0)
            .Where(credit => listedIds.Add(credit.Id))
            .Select(credit => credit.Movie!);
        var released = await ReleasedAsync(context, LeavingOut(context.ServerMovies, movies), limit, cancellationToken).ConfigureAwait(false);
        return Titles(released, await GenreNamesAsync(genres, cancellationToken).ConfigureAwait(false));
    }

    /// <summary>
    /// The most popular movies beyond the server, only <paramref name="genre"/>'s if given, as the app's
    /// <c>popularMoviesToRequest(in:limit:minimum:)</c> (<c>movies(from:limit:filling:listing:)</c> from the first):
    /// Seerr's <c>/discover/movies</c> by popularity, those it would offer, leaving out what's on the server, adult
    /// content while it's hidden and what isn't out to watch at home. It reads the pages <paramref name="limit"/>
    /// covers, then, while it has fewer than <paramref name="minimum"/>, up to <see cref="PagesAhead"/> more.
    /// </summary>
    /// <param name="context">Who it's for.</param>
    /// <param name="genre">The genre, if only its movies.</param>
    /// <param name="limit">The most to give.</param>
    /// <param name="minimum">How few it reads on while it has.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>The movies, most popular first, or null if Seerr couldn't say.</returns>
    public async Task<IReadOnlyList<HomeTitle>?> PopularMoviesAsync(HomeSeerrContext context, SeerrGenre? genre, int limit, int minimum, CancellationToken cancellationToken)
    {
        var genres = Genres(context.Account, TitleKind.Movie);

        // TMDb's ID for the genre, as Seerr takes it; `language` is never sent, as it filters by original language.
        var genreQuery = genre is null ? string.Empty : Path($"&genre={genre.Id}");
        string PageOf(int page) => Path($"discover/movies?page={page}&sortBy=popularity.desc{genreQuery}");

        var covered = Math.Max(1, (limit / MoviesPerPage) + (limit % MoviesPerPage > 0 ? 1 : 0));
        var page = 1;
        if (await ListAsync(context.Account, PageOf(page), page, TitleKind.Movie, cancellationToken).ConfigureAwait(false) is not { } listed)
        {
            return null;
        }

        var movies = await ReleasedAsync(context, LeavingOut(context.ServerMovies, listed.Titles.Where(movie => movie.IsOffered)), int.MaxValue, cancellationToken).ConfigureAwait(false);
        var asked = 1;
        while (page < listed.PageCount && (asked < covered || (movies.Count < minimum && asked < covered + PagesAhead)))
        {
            page++;
            asked++;
            if (await ListAsync(context.Account, PageOf(page), page, TitleKind.Movie, cancellationToken).ConfigureAwait(false) is not { } next)
            {
                return null;
            }

            listed = next;

            // A list can shift between one page and the next, as what's popular does.
            var known = movies.Select(movie => movie.TmdbId).ToHashSet();
            var fresh = LeavingOut(context.ServerMovies, listed.Titles.Where(movie => movie.IsOffered)).Where(movie => !known.Contains(movie.TmdbId));
            movies.AddRange(await ReleasedAsync(context, fresh, int.MaxValue, cancellationToken).ConfigureAwait(false));
        }

        return Titles(movies.Take(limit), await GenreNamesAsync(genres, cancellationToken).ConfigureAwait(false));
    }

    /// <summary>
    /// The most popular shows beyond the server, as the app's <c>popularShowsToRequest(limit:minimum:)</c>: Seerr's
    /// <c>/discover/tv</c> by popularity, those it would offer, that have started airing, leaving out what's on the
    /// server, by TMDb ID among its shows, and adult content while it's hidden, reading on, up to
    /// <see cref="PagesAhead"/> pages past the first, only while it has fewer than <paramref name="minimum"/>.
    /// </summary>
    /// <param name="context">Who it's for.</param>
    /// <param name="limit">The most to give.</param>
    /// <param name="minimum">How few it reads on while it has.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>The shows, most popular first, or null if Seerr couldn't say.</returns>
    public async Task<IReadOnlyList<HomeTitle>?> PopularShowsAsync(HomeSeerrContext context, int limit, int minimum, CancellationToken cancellationToken)
    {
        var genres = Genres(context.Account, TitleKind.Show);
        static string PageOf(int page) => Path($"discover/tv?page={page}&sortBy=popularity.desc");

        var page = 1;
        if (await ListAsync(context.Account, PageOf(page), page, TitleKind.Show, cancellationToken).ConfigureAwait(false) is not { } listed)
        {
            return null;
        }

        var listedIds = new HashSet<int>();
        var shows = new List<Listed>();
        while (true)
        {
            // A list can shift between one page and the next, as what's popular does.
            var fresh = LeavingOut(context.ServerShows, listed.Titles.Where(show => show.IsOffered))
                .Where(show => listedIds.Add(show.TmdbId) && !HidesWithoutAsking(context, show))
                .ToList();
            shows.AddRange(await WithoutAdultContentAskingAsync(context, Aired(fresh, context.Now), cancellationToken).ConfigureAwait(false));
            if (shows.Count >= minimum || page >= listed.PageCount || page > PagesAhead)
            {
                break;
            }

            page++;
            if (await ListAsync(context.Account, PageOf(page), page, TitleKind.Show, cancellationToken).ConfigureAwait(false) is not { } next)
            {
                return null;
            }

            listed = next;
        }

        return Titles(shows.Take(limit), await GenreNamesAsync(genres, cancellationToken).ConfigureAwait(false));
    }

    /// <summary>
    /// Seerr's movie genres (<c>/genres/movie</c>) named as <paramref name="names"/> are, whatever their case, accents
    /// and width (<see cref="GenreKey"/>), in the order named, each once, leaving out a name Seerr has no genre for, as
    /// the app's <c>movieGenres(named:)</c>.
    /// </summary>
    /// <param name="context">Who it's for.</param>
    /// <param name="names">The genres' names, as the server names them.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>The genres, or null if Seerr couldn't say.</returns>
    public async Task<IReadOnlyList<SeerrGenre>?> MovieGenresNamedAsync(HomeSeerrContext context, IReadOnlyList<string> names, CancellationToken cancellationToken)
    {
        if (await Genres(context.Account, TitleKind.Movie).WaitAsync(cancellationToken).ConfigureAwait(false) is not GenreList genres)
        {
            return null;
        }

        var byName = new Dictionary<string, SeerrGenre>(StringComparer.Ordinal);
        foreach (var genre in genres.Genres)
        {
            byName.TryAdd(GenreKey(genre.Name), genre);
        }

        var found = new HashSet<int>();
        return [.. names.Select(name => byName.GetValueOrDefault(GenreKey(name))).OfType<SeerrGenre>().Where(genre => found.Add(genre.Id))];
    }

    /// <summary>A genre's name as <see cref="MovieGenresNamedAsync"/> matches it: whatever its case, accents and
    /// width, as the app's <c>genreKey</c> folds it, as <see cref="AdultContent.Folded"/> does.</summary>
    /// <param name="name">The name.</param>
    /// <returns>It, folded.</returns>
    internal static string GenreKey(string name) => AdultContent.Folded(name);

    /// <summary>
    /// The first <paramref name="limit"/> titles of what's trending today of <paramref name="kind"/>, as Seerr ranks
    /// them, as the app's <c>top(_:limit:)</c>: each one the person can see on the server as the server's item, else,
    /// while Seerr would offer it, those kept for its kind (<see cref="KeptAsync"/>), in rank order. Anything else is
    /// passed over for the next, reading on a page at a time, up to <see cref="PagesAhead"/> past the first.
    /// </summary>
    /// <remarks>
    /// As the app does, it asks about the titles of a page in rank order up to where those that need nothing asked
    /// (<see cref="IsKeptWithoutAsking"/>) would make up the limit, all together, and asks for the next page meanwhile
    /// where a page can't make it up without them.
    /// </remarks>
    private async Task<IReadOnlyList<HomeTitle>?> TopAsync(HomeSeerrContext context, TitleKind kind, int limit, CancellationToken cancellationToken)
    {
        // TMDb numbers movies and shows apart, so each is matched among its own kind on the server.
        var onServer = kind == TitleKind.Show ? context.ServerShows : context.ServerMovies;
        var genres = Genres(context.Account, kind);
        var page = 1;
        if (await Trending(context.Account, kind, page).WaitAsync(cancellationToken).ConfigureAwait(false) is not ListPage listed)
        {
            return null;
        }

        var picks = new List<Pick>();
        var listedIds = new HashSet<int>();
        Task<object?>? nextPage = null;
        while (true)
        {
            var hasNextPage = page < listed.PageCount && page <= PagesAhead;
            var unpicked = new Queue<Listed>(listed.Titles);
            while (picks.Count < limit && unpicked.Count > 0)
            {
                // In rank order, up to where those kept without asking anything would make up the limit.
                var round = new List<Pick>();
                var settled = picks.Count;
                while (settled < limit && unpicked.TryDequeue(out var title))
                {
                    if (!listedIds.Add(title.TmdbId))
                    {
                        continue;
                    }

                    if (onServer.TryGetValue(title.TmdbId, out var serverId))
                    {
                        round.Add(new Pick(serverId, null));
                        settled++;
                    }
                    else if (title.IsOffered)
                    {
                        round.Add(new Pick(null, title));
                        if (IsKeptWithoutAsking(context, title))
                        {
                            settled++;
                        }
                    }
                }

                if (settled < limit && unpicked.Count == 0 && hasNextPage && nextPage is null)
                {
                    // This page makes up the limit only if enough of what's asked about is kept.
                    nextPage = Trending(context.Account, kind, page + 1);
                }

                var kept = await KeptAsync(context, kind, [.. round.Select(pick => pick.Title).OfType<Listed>()], cancellationToken).ConfigureAwait(false);
                var keptIds = kept.Select(title => title.TmdbId).ToHashSet();
                picks.AddRange(round.Where(pick => pick.Title is not { } title || keptIds.Contains(title.TmdbId)));
            }

            if (picks.Count >= limit || !hasNextPage)
            {
                break;
            }

            page++;
            var asked = nextPage ?? Trending(context.Account, kind, page);
            nextPage = null;
            if (await asked.WaitAsync(cancellationToken).ConfigureAwait(false) is not ListPage next)
            {
                return null;
            }

            listed = next;
        }

        // A round's lookups can keep more than the limit needs.
        var names = await GenreNamesAsync(genres, cancellationToken).ConfigureAwait(false);
        return [.. picks.Take(limit).Select(pick => pick.Title is { } title
            ? Title(title, names)
            : new HomeTitle { Id = pick.ServerId!.Value.ToString("N"), IsOnServer = true })];
    }

    /// <summary>A page of what's trending today of <paramref name="kind"/>, every title of that kind on it
    /// (<c>/discover/trending</c> with <c>mediaType</c>, which Seerr takes from 3.2; an older one lists every kind
    /// together, and only the kind asked for is read), as the app's <c>rankedTrendingMovies(page:)</c> and
    /// <c>rankedTrendingShows(page:)</c>.</summary>
    private Task<object?> Trending(int account, TitleKind kind, int page) =>
        Ask(account, Path($"discover/trending?page={page}&mediaType={(kind == TitleKind.Show ? "tv" : "movie")}"), ListLifetime, root => ReadListPage(root, page, kind));

    /// <summary>A page of one of Seerr's lists of <paramref name="kind"/>, as kept, else asked now.</summary>
    private async Task<ListPage?> ListAsync(int account, string path, int page, TitleKind kind, CancellationToken cancellationToken) =>
        await AskAsync(account, path, ListLifetime, root => ReadListPage(root, page, kind), cancellationToken).ConfigureAwait(false);

    /// <summary>
    /// Of Seerr's titles of <paramref name="kind"/> beyond the server that it would offer, those to offer the person,
    /// as the app's <c>kept(_:for:)</c>: movies out to watch at home, shows that have started airing, leaving out
    /// adult content while it's hidden, what's known of it before anything is asked about the rest.
    /// </summary>
    private async Task<IReadOnlyList<Listed>> KeptAsync(HomeSeerrContext context, TitleKind kind, IReadOnlyList<Listed> suggestions, CancellationToken cancellationToken)
    {
        var shown = suggestions.Where(title => !HidesWithoutAsking(context, title)).ToList();
        return kind == TitleKind.Movie
            ? await ReleasedAsync(context, shown, int.MaxValue, cancellationToken).ConfigureAwait(false)
            : await WithoutAdultContentAskingAsync(context, Aired(shown, context.Now), cancellationToken).ConfigureAwait(false);
    }

    /// <summary>Whether <see cref="KeptAsync"/> keeps <paramref name="title"/> without asking anything about it, as
    /// the app's <c>isKeptWithoutAsking(_:for:)</c>: it isn't adult content that's hidden as far as is known, and
    /// it's a movie out long enough ago to be out at home, or a show that has started airing.</summary>
    private static bool IsKeptWithoutAsking(HomeSeerrContext context, Listed title) =>
        !HidesWithoutAsking(context, title)
        && (title.IsShow ? ReleaseOf(title, context.Now) != Release.NotOut : ReleaseOf(title, context.Now) == Release.Out);

    /// <summary>
    /// Of <paramref name="movies"/>, in their order, up to <paramref name="limit"/> that are out to watch at home, as
    /// the app's <c>released(_:limit:now:)</c> where the server checks titles. A movie with no first release date, or
    /// one still to come, is left out without asking anything, and one out more than
    /// <see cref="TitleFacts.HomeReleaseWaitMonths"/> months ago is kept without asking anything; one out since is
    /// kept only if the checks say it's out on digital or disc. Those are asked together, only for as many as could
    /// still make up the limit, then for the next if some aren't out, along with whether each is adult content while
    /// that's hidden. One the checks couldn't say of is left out this time.
    /// </summary>
    private async Task<List<Listed>> ReleasedAsync(HomeSeerrContext context, IEnumerable<Listed> movies, int limit, CancellationToken cancellationToken)
    {
        var now = context.Now;
        var candidates = new Queue<Listed>(movies.Where(movie => !HidesWithoutAsking(context, movie) && ReleaseOf(movie, now) != Release.NotOut));
        var kept = new List<Listed>();
        while (kept.Count < limit && candidates.Count > 0)
        {
            var batch = new List<Listed>();
            while (batch.Count < limit - kept.Count && candidates.TryDequeue(out var movie))
            {
                batch.Add(movie);
            }

            var asking = batch.Where(movie => (context.HidesAdultContent && !movie.IsTrusted) || ReleaseOf(movie, now) == Release.Recent).ToList();
            var checks = await CheckAsync(asking, cancellationToken).ConfigureAwait(false);
            kept.AddRange(batch.Where(movie => !Hides(context, movie, checks)
                && (ReleaseOf(movie, now) == Release.Out || IsOutAtHome(movie, checks, now))));
        }

        return kept;
    }

    /// <summary>Of <paramref name="titles"/>, those to show the person, as the app's
    /// <c>withoutAdultContentAsking(about:)</c>: all of them unless they hide adult content, else those not known to
    /// be, once the checks have said of each not rated well by many.</summary>
    private async Task<IReadOnlyList<Listed>> WithoutAdultContentAskingAsync(HomeSeerrContext context, IEnumerable<Listed> titles, CancellationToken cancellationToken)
    {
        var candidates = titles.Where(title => !HidesWithoutAsking(context, title)).ToList();
        if (!context.HidesAdultContent)
        {
            return candidates;
        }

        var checks = await CheckAsync([.. candidates.Where(title => !title.IsTrusted)], cancellationToken).ConfigureAwait(false);
        return [.. candidates.Where(title => !Hides(context, title, checks))];
    }

    /// <summary>What the checks say of each of <paramref name="titles"/>, by title: nothing asked for none.</summary>
    private async Task<Dictionary<TitleKey, TitleCheck>> CheckAsync(IReadOnlyList<Listed> titles, CancellationToken cancellationToken)
    {
        if (titles.Count == 0)
        {
            return [];
        }

        var keys = titles.Select(title => title.Key).Distinct().ToList();
        var checks = await _checks.CheckAsync(keys, cancellationToken).ConfigureAwait(false);
        return keys.Zip(checks).ToDictionary(pair => pair.First, pair => pair.Second);
    }

    /// <summary>Whether <paramref name="title"/> is left out whatever the checks would say of it, as the app's
    /// <c>hidesWithoutAsking(_:)</c>: the person hides adult content, and it's not rated well by many and its own
    /// words are adult content's.</summary>
    private static bool HidesWithoutAsking(HomeSeerrContext context, Listed title) =>
        context.HidesAdultContent && !title.IsTrusted && title.HasAdultWords;

    /// <summary>Whether <paramref name="title"/> is left out as adult content, as the app's <c>hides(_:)</c>: the
    /// person hides it, it's not rated well by many, and its own words are adult content's, or the checks say it is,
    /// or, asked, couldn't say.</summary>
    private static bool Hides(HomeSeerrContext context, Listed title, Dictionary<TitleKey, TitleCheck> checks) =>
        context.HidesAdultContent && !title.IsTrusted
        && (title.HasAdultWords || (checks.TryGetValue(title.Key, out var check) && check.IsAdultContent != false));

    /// <summary>Whether the checks say a movie out lately is out at home by <paramref name="now"/>: out by the
    /// server's clock, or its digital or disc release by then, as the app reads them (<c>checkOnServer(_:)</c>).</summary>
    private static bool IsOutAtHome(Listed movie, Dictionary<TitleKey, TitleCheck> checks, DateTimeOffset now) =>
        checks.TryGetValue(movie.Key, out var check) && check.IsOutAtHome is { } isOut && (isOut || check.HomeReleaseDate <= now);

    /// <summary>What a title's first release, or first air date, says of whether it's out at home
    /// <paramref name="now"/>, as the app's <c>releaseCheck(premiering:now:)</c>.</summary>
    private static Release ReleaseOf(Listed title, DateTimeOffset now)
    {
        if (title.Premiere is not { } premiere || premiere > now)
        {
            return Release.NotOut;
        }

        return premiere.AddMonths(TitleFacts.HomeReleaseWaitMonths) < now ? Release.Out : Release.Recent;
    }

    /// <summary>Of <paramref name="shows"/>, those that have started airing <paramref name="now"/>, as the app's
    /// <c>aired(_:now:)</c>.</summary>
    private static IEnumerable<Listed> Aired(IEnumerable<Listed> shows, DateTimeOffset now) =>
        shows.Where(show => ReleaseOf(show, now) != Release.NotOut);

    /// <summary>Of <paramref name="titles"/>, those whose TMDb IDs aren't among <paramref name="onServer"/>, as the
    /// app's <c>leavingOut(_:from:limit:)</c>.</summary>
    private static IEnumerable<Listed> LeavingOut(IReadOnlyDictionary<int, Guid> onServer, IEnumerable<Listed> titles) =>
        titles.Where(title => !onServer.ContainsKey(title.TmdbId));

    private static List<HomeTitle> Titles(IEnumerable<Listed> titles, IReadOnlyDictionary<int, string> genreNames) =>
        [.. titles.Select(title => Title(title, genreNames))];

    /// <summary>A title beyond the server as Home's rows read it, with Seerr's description of it as it came, and its
    /// genres named as the app names them (<c>MediaItem(_:genreNames:)</c>).</summary>
    private static HomeTitle Title(Listed title, IReadOnlyDictionary<int, string> genreNames) => new()
    {
        Id = Path($"{(title.IsShow ? "seerr-tv" : "seerr-movie")}-{title.TmdbId}"),
        IsOnServer = false,
        IsShow = title.IsShow,
        Genres = [.. title.GenreIds.Select(id => genreNames.GetValueOrDefault(id)).OfType<string>()],
        TmdbId = title.TmdbId,
        Seerr = title.Element,
    };

    // Seerr's genres

    /// <summary>Seerr's movie genres, or its TV genres, which TMDb names and numbers apart (<c>/genres/movie</c>,
    /// <c>/genres/tv</c>), as kept for the account, else asked now.</summary>
    private Task<object?> Genres(int account, TitleKind kind) =>
        Ask(account, kind == TitleKind.Show ? "genres/tv" : "genres/movie", GenresLifetime, ReadGenres);

    /// <summary>The genres' names by TMDb's IDs for them, as the app's <c>genreNames(of:)</c>: none if Seerr couldn't
    /// say, so the titles come without them, and they're asked again next time.</summary>
    private static async Task<IReadOnlyDictionary<int, string>> GenreNamesAsync(Task<object?> genres, CancellationToken cancellationToken)
    {
        var names = new Dictionary<int, string>();
        if (await genres.WaitAsync(cancellationToken).ConfigureAwait(false) is GenreList found)
        {
            foreach (var genre in found.Genres)
            {
                names.TryAdd(genre.Id, genre.Name);
            }
        }

        return names;
    }

    // Asking Seerr

    /// <summary>A path or query with numbers in it, written as Seerr reads them.</summary>
    private static string Path(FormattableString path) => path.ToString(CultureInfo.InvariantCulture);

    private async Task<T?> AskAsync<T>(int account, string path, TimeSpan lifetime, Func<JsonElement, T?> read, CancellationToken cancellationToken)
        where T : class =>
        (T?)await Ask(account, path, lifetime, read).WaitAsync(cancellationToken).ConfigureAwait(false);

    /// <summary>
    /// What Seerr answers <paramref name="path"/> with for <paramref name="account"/>, as <paramref name="read"/>
    /// reads it: as kept, while it's younger than <paramref name="lifetime"/>, else asked now, shared by whoever asks
    /// meanwhile. Null if Seerr couldn't be reached, answered an error, or didn't answer as Seerr does, which isn't
    /// kept. The ask goes on for the next caller whoever stops waiting, and never fails.
    /// </summary>
    private Task<object?> Ask(int account, string path, TimeSpan lifetime, Func<JsonElement, object?> read)
    {
        var now = _time.GetUtcNow();
        var entry = _kept.AddOrUpdate(
            (account, path),
            _ => NewEntry(account, path, lifetime, read, now),
            (_, kept) => IsStale(kept, now) ? NewEntry(account, path, lifetime, read, now) : kept);
        if (_kept.Count > MaximumKept)
        {
            Trim(now);
        }

        return entry.Answer.Value;
    }

    private Entry NewEntry(int account, string path, TimeSpan lifetime, Func<JsonElement, object?> read, DateTimeOffset now) =>
        new(new Lazy<Task<object?>>(() => FetchAsync(account, path, read), LazyThreadSafetyMode.ExecutionAndPublication), now, lifetime);

    /// <summary>Whether what's kept is too old to stand, or failed: an ask on its way never is.</summary>
    private static bool IsStale(Entry entry, DateTimeOffset now)
    {
        if (!entry.Answer.IsValueCreated || !entry.Answer.Value.IsCompleted)
        {
            return false;
        }

        return entry.Answer.Value.Result is null || now - entry.Asked >= entry.Lifetime;
    }

    /// <summary>Lets go of what's stale, then of the oldest, until a tenth of the room is free.</summary>
    private void Trim(DateTimeOffset now)
    {
        foreach (var (key, entry) in _kept)
        {
            if (IsStale(entry, now))
            {
                _kept.TryRemove(new KeyValuePair<(int Account, string Path), Entry>(key, entry));
            }
        }

        var excess = _kept.Count - (MaximumKept * 9 / 10);
        if (excess > 0)
        {
            foreach (var (key, entry) in _kept.OrderBy(kept => kept.Value.Asked).Take(excess).ToList())
            {
                _kept.TryRemove(new KeyValuePair<(int Account, string Path), Entry>(key, entry));
            }
        }
    }

    private async Task<object?> FetchAsync(int account, string path, Func<JsonElement, object?> read)
    {
        try
        {
            using var response = await _seerr.SendAsync(HttpMethod.Get, path, null, null, account, CancellationToken.None).ConfigureAwait(false);
            if (!response.IsSuccessStatusCode)
            {
                _logger.LogDebug("Seerr answered HTTP {Status} for {Path}", (int)response.StatusCode, path);
                return null;
            }

            var body = await response.Content.ReadAsByteArrayAsync().ConfigureAwait(false);
            using var document = JsonDocument.Parse(body);

            // What's kept outlives the document it was read from.
            var answer = read(document.RootElement.Clone());
            if (answer is null)
            {
                _logger.LogDebug("Seerr didn't answer {Path} as Seerr does", path);
            }

            return answer;
        }
        catch (Exception exception) when (exception is SeerrUnavailableException or JsonException or HttpRequestException or TaskCanceledException or IOException)
        {
            _logger.LogDebug(exception, "Couldn't ask Seerr for {Path}", path);
            return null;
        }
        catch (Exception exception) when (exception is not OutOfMemoryException)
        {
            // Says nothing, as any ask that failed, rather than failing the rows that share it.
            _logger.LogWarning(exception, "Asking Seerr for {Path} failed", path);
            return null;
        }
    }

    // Reading Seerr's answers

    /// <summary>
    /// A page of one of Seerr's lists to discover (<c>/discover/trending</c>, <c>/discover/movies</c>,
    /// <c>/discover/tv</c>), as the app reads one (<c>SeerrAPI.MoviePage</c>, <c>ShowPage</c>): its titles of
    /// <paramref name="kind"/>, leaving out any of another kind (marked so by <c>mediaType</c>) or that doesn't read as
    /// one, and how many pages there are, as Seerr says, up to <see cref="LastPage"/>.
    /// </summary>
    private static ListPage? ReadListPage(JsonElement root, int page, TitleKind kind)
    {
        if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("results", out var results) || results.ValueKind != JsonValueKind.Array)
        {
            return null;
        }

        var wanted = kind == TitleKind.Show ? "tv" : "movie";
        var titles = new List<Listed>();
        foreach (var result in results.EnumerateArray())
        {
            // Seerr marks each title's kind; one that isn't marked is read as the kind asked for.
            if ((StringOf(result, "mediaType") ?? wanted) == wanted && ReadTitle(result, kind) is { } title)
            {
                titles.Add(title);
            }
        }

        return new ListPage(titles, Math.Min(IntOf(root, "totalPages") ?? page, LastPage));
    }

    /// <summary>The first page of <c>/movie/{id}/recommendations</c> or <c>/similar</c>, as the app reads it
    /// (<c>SeerrAPI.MovieResults</c>): nothing if any of it doesn't read as a movie.</summary>
    private static ListPage? ReadMovieResults(JsonElement root)
    {
        if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("results", out var results) || results.ValueKind != JsonValueKind.Array)
        {
            return null;
        }

        var titles = new List<Listed>();
        foreach (var result in results.EnumerateArray())
        {
            if (ReadTitle(result, TitleKind.Movie) is not { } title)
            {
                return null;
            }

            titles.Add(title);
        }

        return new ListPage(titles, 1);
    }

    /// <summary>
    /// Everything TMDb credits someone on (<c>/person/{id}/combined_credits</c>), as the app reads it
    /// (<c>SeerrAPI.CombinedCredits</c>): what they're in, then what they worked on, each with its job, its popularity,
    /// and, if it's a movie, it as Seerr's lists have one. Nothing if a credit has no ID.
    /// </summary>
    private static CreditList? ReadCredits(JsonElement root)
    {
        if (root.ValueKind != JsonValueKind.Object)
        {
            return null;
        }

        var cast = ReadCreditArray(root, "cast");
        var crew = ReadCreditArray(root, "crew");
        return cast is null || crew is null ? null : new CreditList(cast, crew);
    }

    private static List<Credit>? ReadCreditArray(JsonElement root, string name)
    {
        if (!root.TryGetProperty(name, out var credits) || credits.ValueKind == JsonValueKind.Null)
        {
            return [];
        }

        if (credits.ValueKind != JsonValueKind.Array)
        {
            return null;
        }

        var read = new List<Credit>();
        foreach (var credit in credits.EnumerateArray())
        {
            if (credit.ValueKind != JsonValueKind.Object || IntOf(credit, "id") is not { } id)
            {
                return null;
            }

            // A movie, as the app reads a credit (`PersonCredit.movie`): marked so, with a title.
            var movie = StringOf(credit, "mediaType") == "movie" ? ReadTitle(credit, TitleKind.Movie) : null;
            read.Add(new Credit(id, StringOf(credit, "job"), DoubleOf(credit, "popularity"), movie));
        }

        return read;
    }

    /// <summary>Seerr's genres, as it lists them (<c>/genres/movie</c>, <c>/genres/tv</c>), leaving out one without a
    /// name, as the app's <c>movieGenres(session:)</c> and <c>showGenres(session:)</c>: nothing if one has no
    /// ID.</summary>
    private static GenreList? ReadGenres(JsonElement root)
    {
        if (root.ValueKind != JsonValueKind.Array)
        {
            return null;
        }

        var genres = new List<SeerrGenre>();
        foreach (var genre in root.EnumerateArray())
        {
            if (genre.ValueKind != JsonValueKind.Object || IntOf(genre, "id") is not { } id)
            {
                return null;
            }

            if (StringOf(genre, "name") is { Length: > 0 } name)
            {
                genres.Add(new SeerrGenre(id, name));
            }
        }

        return new GenreList(genres);
    }

    /// <summary>
    /// A movie (Seerr's <c>MovieResult</c>) or a show (<c>TvResult</c>) as one of its lists has it, as far as Home's
    /// rows read it, as the app reads it (<c>MediaItem(_:genreNames:)</c>): its ID and its title or name, which it
    /// must have, its original title only where it differs, and the rest where Seerr gives it.
    /// </summary>
    private static Listed? ReadTitle(JsonElement element, TitleKind kind)
    {
        var isShow = kind == TitleKind.Show;
        if (element.ValueKind != JsonValueKind.Object || IntOf(element, "id") is not { } id
            || StringOf(element, isShow ? "name" : "title") is not { } name)
        {
            return null;
        }

        var original = StringOf(element, isShow ? "originalName" : "originalTitle");
        var genreIds = new List<int>();
        if (element.TryGetProperty("genreIds", out var genres) && genres.ValueKind == JsonValueKind.Array)
        {
            foreach (var genre in genres.EnumerateArray())
            {
                if (genre.ValueKind == JsonValueKind.Number && genre.TryGetInt32(out var genreId))
                {
                    genreIds.Add(genreId);
                }
            }
        }

        var status = element.TryGetProperty("mediaInfo", out var mediaInfo) && mediaInfo.ValueKind == JsonValueKind.Object
            ? IntOf(mediaInfo, "status")
            : null;
        var originalName = string.IsNullOrEmpty(original) || original == name ? null : original;
        var overview = StringOf(element, "overview") is { Length: > 0 } text ? text : null;
        return new Listed(element, id, isShow, name)
        {
            OriginalName = originalName,
            Overview = overview,
            HasAdultWords = AdultContent.Matches(AdultContent.Text(name, originalName, overview)),
            PosterPath = StringOf(element, "posterPath"),
            Premiere = Day(StringOf(element, isShow ? "firstAirDate" : "releaseDate")),
            VoteAverage = DoubleOf(element, "voteAverage"),
            VoteCount = IntOf(element, "voteCount"),
            GenreIds = genreIds,
            IsMarkedAdult = element.TryGetProperty("adult", out var adult) && adult.ValueKind == JsonValueKind.True,
            Status = status,
        };
    }

    /// <summary>A TMDb date, "2008-07-16", as midnight UTC on that day, as the app reads one (<c>day(of:)</c>).</summary>
    private static DateTimeOffset? Day(string? date)
    {
        var parts = (date ?? string.Empty).Split('-');
        if (parts.Length != 3
            || !int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out var year)
            || !int.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out var month)
            || !int.TryParse(parts[2], NumberStyles.None, CultureInfo.InvariantCulture, out var day)
            || year is < 1 or > 9999 || month is < 1 or > 12 || day < 1 || day > DateTime.DaysInMonth(year, month))
        {
            return null;
        }

        return new DateTimeOffset(year, month, day, 0, 0, 0, TimeSpan.Zero);
    }

    private static string? StringOf(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString() : null;

    private static int? IntOf(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out var number) ? number : null;

    private static double? DoubleOf(JsonElement element, string name) =>
        element.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.Number && value.TryGetDouble(out var number) ? number : null;

    /// <summary>A movie or show from one of Seerr's lists, as far as Home's rows read it, with Seerr's description of
    /// it as it came.</summary>
    /// <param name="Element">Seerr's description of it, as it came.</param>
    /// <param name="TmdbId">Its ID on TMDb.</param>
    /// <param name="IsShow">Whether it's a show.</param>
    /// <param name="Name">Its title, or a show's name.</param>
    private sealed record Listed(JsonElement Element, int TmdbId, bool IsShow, string Name)
    {
        /// <summary>Gets its title as it first came out, in its own language, where that differs.</summary>
        public string? OriginalName { get; init; }

        /// <summary>Gets what it's about.</summary>
        public string? Overview { get; init; }

        /// <summary>Gets a value indicating whether its own words, as Seerr lists it to the person, are adult
        /// content's: its title, overview and original title, as the app reads them (<c>isAdultContent(_:)</c>),
        /// beside what the checks read in Seerr's description of it to its admin.</summary>
        public bool HasAdultWords { get; init; }

        /// <summary>Gets its poster's path on TMDb.</summary>
        public string? PosterPath { get; init; }

        /// <summary>Gets when it first came out, or a show first aired, as midnight UTC on that day.</summary>
        public DateTimeOffset? Premiere { get; init; }

        /// <summary>Gets TMDb's community rating, out of 10.</summary>
        public double? VoteAverage { get; init; }

        /// <summary>Gets how many gave it.</summary>
        public int? VoteCount { get; init; }

        /// <summary>Gets TMDb's IDs of its genres.</summary>
        public IReadOnlyList<int> GenreIds { get; init; } = [];

        /// <summary>Gets a value indicating whether TMDb marks a movie adult.</summary>
        public bool IsMarkedAdult { get; init; }

        /// <summary>Gets Seerr's own status for it (<c>MediaStatus</c>: 4 partly there, 5 there, 6 blocklisted), if
        /// it has a record of it.</summary>
        public int? Status { get; init; }

        /// <summary>Gets it as the checks know it.</summary>
        public TitleKey Key => new(IsShow ? TitleKind.Show : TitleKind.Movie, TmdbId);

        /// <summary>
        /// Gets a value indicating whether it's one to offer someone to ask for, as the app's <c>isOffered</c>: it has
        /// a poster (the owner's call), Seerr hasn't blocklisted it, and, for a movie, TMDb doesn't mark it adult and
        /// Seerr hasn't any of it on its own media server; for a show, Seerr hasn't all of it there, so one with some
        /// seasons there is, for the rest.
        /// </summary>
        public bool IsOffered => !string.IsNullOrEmpty(PosterPath) && (IsShow
            ? Status is not (5 or 6)
            : !IsMarkedAdult && Status is not (4 or 5 or 6));

        /// <summary>Gets a value indicating whether it's rated well by so many that it's never hidden as adult
        /// content, as the app's <c>WeightedRating.isTrusted</c> (<see cref="TitleFacts.IsTrusted"/>), by its rating
        /// as Seerr lists it.</summary>
        public bool IsTrusted => new TitleFacts(Key.Kind, false, false, false, VoteAverage, VoteCount, null, null).IsTrusted;
    }

    /// <summary>A page of one of Seerr's lists: its titles, and how many pages the list has.</summary>
    private sealed record ListPage(IReadOnlyList<Listed> Titles, int PageCount);

    /// <summary>Everything TMDb credits someone on: what they're in, and what they worked on.</summary>
    private sealed record CreditList(IReadOnlyList<Credit> Cast, IReadOnlyList<Credit> Crew);

    /// <summary>A title TMDb credits someone on: its ID, their job on it, how popular it is, and it if it's a
    /// movie.</summary>
    private sealed record Credit(int Id, string? Job, double? Popularity, Listed? Movie);

    /// <summary>Seerr's genres of one kind.</summary>
    private sealed record GenreList(IReadOnlyList<SeerrGenre> Genres);

    /// <summary>One of a Top 10's titles: the server's, by its identifier, or Seerr's.</summary>
    private readonly record struct Pick(Guid? ServerId, Listed? Title);

    /// <summary>An answer kept: its ask, started once it's first wanted, when it was asked, and how long it
    /// stands.</summary>
    private sealed record Entry(Lazy<Task<object?>> Answer, DateTimeOffset Asked, TimeSpan Lifetime);
}
