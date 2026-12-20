using Jellyfin.Plugin.Portfolio.Seerr;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Makes one person's Home rows, a source at a time (<see cref="HomeRowSource"/>), as the app's <c>HomeViewModel</c>
/// makes each of its own (its <c>ask(_:session:)</c> and the rules in <c>HomeViewModel+RowSources.swift</c>), from the
/// server's library as they may see it (<see cref="IHomeLibrary"/>), and from Seerr as their own Seerr account, while
/// it's available to them (<see cref="IHomeSeerr"/>). What several sources share, such as what they watched, is asked
/// once for all of them. One maker is one load of their rows: a new load makes a new one.
/// </summary>
internal sealed class HomeRowMaker
{
    /// <summary>How many of a library's latest its row shows, the app's (<c>latestCount</c>).</summary>
    internal const int LatestCount = 16;

    /// <summary>How many places each Top 10 has, the app's.</summary>
    internal const int TopCount = 10;

    /// <summary>How many movies a recommendation's row aims at, the app's (<c>recommendedMovieCount</c>).</summary>
    internal const int RecommendedMovieCount = 15;

    /// <summary>How many movies each recommendation is asked for, the app's (<c>recommendedMoviesAsked</c>).</summary>
    internal const int RecommendedMoviesAsked = 30;

    /// <summary>How many places Seerr's suggestions keep in a recommendation's row, the owner's call (the app's
    /// <c>suggestedMovieCount</c>).</summary>
    internal const int SuggestedMovieCount = 6;

    /// <summary>How many suggestions Seerr is asked for, for a row, the app's.</summary>
    internal const int SuggestionsAsked = 20;

    /// <summary>How many movies Tailored for You shows, the app's (<c>tailoredCount</c>).</summary>
    internal const int TailoredCount = 15;

    /// <summary>How many movies watched most recently the profile's taste is read from, the app's
    /// (<c>tasteHistoryCount</c>).</summary>
    internal const int TasteHistoryCount = 50;

    /// <summary>How many of the people who count most Tailored for You looks for movies of, the app's.</summary>
    internal const int LeadingPeopleAsked = 12;

    /// <summary>How many of the genres that count most Tailored for You looks for movies in, the app's.</summary>
    internal const int LeadingGenresAsked = 3;

    /// <summary>How many movies of each kind Tailored for You scores, the app's (<c>candidatesAsked</c>).</summary>
    internal const int CandidatesAsked = 60;

    /// <summary>How many titles a genre's row shows, the app's (<c>genreRowItemCount</c>).</summary>
    internal const int GenreRowItemCount = 15;

    /// <summary>How many titles a genre's row asks for, the app's (<c>genreItemsAsked</c>), so it still fills once
    /// what's in Continue Watching is left out.</summary>
    internal const int GenreItemsAsked = 30;

    /// <summary>How many episodes played most recently the profile's taste in shows is read from, the app's
    /// (<c>showHistoryCount</c>).</summary>
    internal const int ShowHistoryCount = 200;

    /// <summary>How many titles each of Seerr's rows to request shows, the app's (<c>requestRowCount</c>).</summary>
    internal const int RequestRowCount = 15;

    /// <summary>How many favorites their row shows, the app's (<c>favoritesCount</c>).</summary>
    internal const int FavoritesCount = 24;

    /// <summary>How many of a collection's items its row shows, the app's (<c>collectionItemCount</c>).</summary>
    internal const int CollectionItemCount = 30;

    /// <summary>How few items a collection's row shows with at all, the app's (<c>collectionMinimumCount</c>).</summary>
    internal const int CollectionMinimumCount = 3;

    /// <summary>How many of what they're partway through, and of the next episodes, Continue Watching asks for, the
    /// app's.</summary>
    internal const int ContinueWatchingCount = 24;

    /// <summary>The identifier of Continue Watching's row, the app's (<c>continueWatchingID</c>).</summary>
    internal const string ContinueWatchingId = "continue-watching";

    /// <summary>How long Seerr has to answer for a row before it's made without, and asked again next time, mine:
    /// longer than the app's 2 s, as the server makes its rows ahead of the app asking for them.</summary>
    internal static readonly TimeSpan SeerrTimeout = TimeSpan.FromSeconds(10);

    private readonly IHomeLibrary _library;
    private readonly IHomeSeerr? _seerr;
    private readonly Func<CancellationToken, Task<HomeSeerrContext?>> _seerrContext;
    private readonly Guid _user;
    private readonly DateTimeOffset _now;
    private readonly CancellationToken _cancellation;
    private readonly Lazy<Task<HomeSeerrContext?>> _seerrAsk;
    private readonly Lazy<Task<IReadOnlyList<LibraryItem>>> _continueWatching;
    private readonly Lazy<Task<Tailored?>> _tailored;
    private readonly Lazy<Task<ShowTaste?>> _showTaste;
    private readonly Lazy<Task<IReadOnlyList<TasteGenre>?>> _showGenres;
    private readonly Lazy<Task<IReadOnlyDictionary<string, LibraryGenre>?>> _movieGenres;
    private readonly Lazy<Task<IReadOnlyList<LibraryRecommendation>?>> _leadingRecommendations;
    private readonly Lazy<Task<IReadOnlyList<LibraryRecommendation>?>> _recommendations;
    private readonly Lazy<Task<IReadOnlyList<LibraryView>>> _latestLibraries;
    private readonly Lazy<Task<IReadOnlyDictionary<Guid, int>?>> _movieTmdbIds;
    private readonly Dictionary<int, Lazy<Task<CollectionBatch?>>> _collectionBatches = [];
    private readonly object _batchesLock = new();
    private int _incomplete;

    /// <summary>Initializes a new instance of the <see cref="HomeRowMaker"/> class.</summary>
    /// <param name="library">The server's library, as the person may see it.</param>
    /// <param name="seerr">Seerr's lists, if the server has a Seerr.</param>
    /// <param name="seerrContext">Who the person is on Seerr, and what's on the server, for asking Seerr: null while
    /// Seerr isn't available to them. Asked once, as the first row that asks Seerr needs it.</param>
    /// <param name="user">The person.</param>
    /// <param name="now">Now, which how recently collections were added is counted from.</param>
    /// <param name="cancellation">Ends the load, and what it shares.</param>
    internal HomeRowMaker(
        IHomeLibrary library,
        IHomeSeerr? seerr,
        Func<CancellationToken, Task<HomeSeerrContext?>> seerrContext,
        Guid user,
        DateTimeOffset now,
        CancellationToken cancellation)
    {
        _library = library;
        _seerr = seerr;
        _seerrContext = seerrContext;
        _user = user;
        _now = now;
        _cancellation = cancellation;
        _seerrAsk = Shared(() => _seerr is null ? Task.FromResult<HomeSeerrContext?>(null) : _seerrContext(_cancellation));
        _continueWatching = Shared(FindContinueWatchingAsync);
        _tailored = Shared(FindTailoredAsync);
        _showTaste = Shared(AskShowTasteAsync);
        _showGenres = Shared(FindShowGenresAsync);
        _movieGenres = Shared(FindMovieGenresAsync);
        _leadingRecommendations = Shared(() => FindRecommendationsAsync(HomeRowSource.LeadingRecommendationCount));
        _recommendations = Shared(() => FindRecommendationsAsync(HomeRowSource.RecommendationCount));
        _latestLibraries = Shared(FindLatestLibrariesAsync);
        _movieTmdbIds = Shared(FindMovieTmdbIdsAsync);
    }

    /// <summary>The libraries with a Latest row, in the person's order, which the sources after the first follow
    /// (<see cref="HomeRowSource.Sources"/>).</summary>
    /// <returns>The libraries.</returns>
    internal Task<IReadOnlyList<LibraryView>> LatestLibrariesAsync() => _latestLibraries.Value;

    /// <summary>Gets a value indicating whether every row it has made so far is all its source would give: not where
    /// something couldn't be asked, or Seerr didn't answer in time, so the rows are made again sooner.</summary>
    internal bool IsComplete => Volatile.Read(ref _incomplete) == 0;

    /// <summary>
    /// Continue Watching, as the app's <c>continueWatching(resume:nextUp:)</c> makes it: what they're partway through,
    /// most recently watched first, then the next episode of each show they're watching that they haven't started. A
    /// show they're partway through an episode of already isn't listed twice. Never one of the rows the plugin gives,
    /// as the app makes its own, but the rows after it leave out what's in it, and keep their distance from it.
    /// </summary>
    /// <returns>Its row, which may have no titles.</returns>
    /// <remarks>It's placed as a Latest row would be, as what it is matters only for the rows after it: never a
    /// special section.</remarks>
    internal async Task<HomeRow> ContinueWatchingAsync()
    {
        var items = await _continueWatching.Value.ConfigureAwait(false);
        return new HomeRow { Id = ContinueWatchingId, Kind = HomeRowKind.Latest, Titles = [.. items.Select(item => item.Title)] };
    }

    /// <summary>How Home's rows are ranked for the person (<see cref="HomeRowRanking"/>): by the genres they watch
    /// movies in, from the very <see cref="Taste"/> that picks Tailored for You, and those they watch shows in
    /// (<see cref="ShowTaste"/>). It knows nothing of what couldn't be found.</summary>
    /// <returns>The ranking.</returns>
    internal async Task<HomeRowRanking> RankingAsync()
    {
        var tailored = _tailored.Value;
        var showTaste = FindShowTasteAsync();
        var movies = (await tailored.ConfigureAwait(false))?.Taste.GenreAffinities;
        var shows = (await showTaste.ConfigureAwait(false))?.GenreAffinities;
        return new HomeRowRanking(_now, movies, shows);
    }

    /// <summary>The rows <paramref name="source"/> gives, in order, as the app's <c>ask(_:session:)</c> and
    /// <c>finished(_:of:leavingOut:)</c> make them, and whether they're all it would give: not where something
    /// couldn't be asked, or Seerr didn't answer in time, so they're asked again next time.</summary>
    /// <param name="source">The source.</param>
    /// <returns>Its rows, and whether they're complete.</returns>
    internal async Task<(IReadOnlyList<HomeRow> Rows, bool IsComplete)> RowsAsync(HomeRowSource source)
    {
        var found = await AskAsync(source).ConfigureAwait(false);
        if (!found.IsComplete)
        {
            Interlocked.Exchange(ref _incomplete, 1);
        }

        return found;
    }

    private async Task<(IReadOnlyList<HomeRow> Rows, bool IsComplete)> AskAsync(HomeRowSource source)
    {
        try
        {
            return source.Kind switch
            {
                HomeRowKind.TailoredForYou => await TailoredForYouAsync().ConfigureAwait(false),
                HomeRowKind.TopMovies => await TopAsync(HomeRowKind.TopMovies, "top-movies").ConfigureAwait(false),
                HomeRowKind.TopShows => await TopAsync(HomeRowKind.TopShows, "top-shows").ConfigureAwait(false),
                HomeRowKind.Recommendation => await RecommendationRowsAsync(source.Rank).ConfigureAwait(false),
                HomeRowKind.Latest => await LatestAsync(source.LibraryId).ConfigureAwait(false),
                HomeRowKind.Favorites => await FavoritesAsync().ConfigureAwait(false),
                HomeRowKind.GenreMovies => await GenreMoviesAsync(source.Rank).ConfigureAwait(false),
                HomeRowKind.GenreShows => await GenreShowsAsync(source.Rank).ConfigureAwait(false),
                HomeRowKind.PopularMoviesToRequest => await RequestRowAsync(
                    "popular-movies-to-request",
                    HomeRowKind.PopularMoviesToRequest,
                    null,
                    (seerr, context, token) => seerr.PopularMoviesAsync(context, null, RequestRowCount, HomeRows.MinimumRowCount, token)).ConfigureAwait(false),
                HomeRowKind.PopularShowsToRequest => await RequestRowAsync(
                    "popular-shows-to-request",
                    HomeRowKind.PopularShowsToRequest,
                    null,
                    (seerr, context, token) => seerr.PopularShowsAsync(context, RequestRowCount, HomeRows.MinimumRowCount, token)).ConfigureAwait(false),
                HomeRowKind.PopularGenreMoviesToRequest => await PopularGenreMoviesAsync(source.Rank).ConfigureAwait(false),
                HomeRowKind.Person => await PersonAsync(source.Rank).ConfigureAwait(false),
                HomeRowKind.Collection => await CollectionAsync(source.Rank).ConfigureAwait(false),
                _ => ([], true),
            };
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            // As the app's `try?`: a row that can't be made is left out, and asked again next time.
            return ([], false);
        }
    }

    private static Lazy<Task<T>> Shared<T>(Func<Task<T>> ask) => new(ask, LazyThreadSafetyMode.ExecutionAndPublication);

    private static IReadOnlyList<HomeTitle> Titles(IEnumerable<LibraryItem> items) => [.. items.Select(item => item.Title)];

    // MARK: Rows

    private async Task<(IReadOnlyList<HomeRow>, bool)> TailoredForYouAsync()
    {
        var tailored = await _tailored.Value.ConfigureAwait(false);
        if (tailored is null)
        {
            return ([], false);
        }

        var started = (await _continueWatching.Value.ConfigureAwait(false)).Select(item => item.Id).ToHashSet();
        var items = tailored.Items.Where(item => !started.Contains(item.Id)).ToList();
        if (items.Count < HomeRows.MinimumRowCount)
        {
            return ([], true);
        }

        return ([new HomeRow { Id = "tailored-for-you", Kind = HomeRowKind.TailoredForYou, Titles = Titles(items) }], true);
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> TopAsync(HomeRowKind kind, string id)
    {
        if (await _seerrAsk.Value.ConfigureAwait(false) is not { } context || _seerr is null)
        {
            return ([], true);
        }

        var titles = await WithinSeerrTimeout(token => kind == HomeRowKind.TopMovies
            ? _seerr.TopMoviesAsync(context, TopCount, token)
            : _seerr.TopShowsAsync(context, TopCount, token)).ConfigureAwait(false);
        if (titles is null)
        {
            return ([], false);
        }

        var filled = await FilledAsync(titles).ConfigureAwait(false);
        return (filled.Count == 0 ? [] : [new HomeRow { Id = id, Kind = kind, Titles = filled }], true);
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> LatestAsync(string? libraryId)
    {
        var libraries = await _latestLibraries.Value.ConfigureAwait(false);
        if (libraries.FirstOrDefault(library => library.Id.ToString("N") == libraryId) is not { } library)
        {
            return ([], true);
        }

        var items = await _library.LatestAsync(_user, library, LatestCount, _cancellation).ConfigureAwait(false);
        if (items.Count == 0)
        {
            return ([], true);
        }

        return ([new HomeRow { Id = $"latest-{libraryId}", Kind = HomeRowKind.Latest, Name = library.Name, Titles = Titles(items) }], true);
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> FavoritesAsync()
    {
        var items = await _library.FavoritesAsync(_user, FavoritesCount, _cancellation).ConfigureAwait(false);
        if (items.Count < HomeRows.FavoritesMinimumCount)
        {
            return ([], true);
        }

        return ([new HomeRow { Id = "favorites", Kind = HomeRowKind.Favorites, Titles = Titles(items) }], true);
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> GenreMoviesAsync(int rank)
    {
        var tailored = await _tailored.Value.ConfigureAwait(false);
        if (tailored is null)
        {
            return ([], false);
        }

        if (rank >= tailored.Genres.Count)
        {
            return ([], true);
        }

        if (await _movieGenres.Value.ConfigureAwait(false) is not { } genres)
        {
            return ([], false);
        }

        if (!genres.TryGetValue(AdultContent.Folded(tailored.Genres[rank]), out var genre))
        {
            return ([], true);
        }

        var items = await _library.UnwatchedMoviesInGenreAsync(_user, genre.Id, GenreItemsAsked, _cancellation).ConfigureAwait(false);
        var started = (await _continueWatching.Value.ConfigureAwait(false)).Select(item => item.Id).ToHashSet();
        return (GenreRow($"genre-movies-{genre.Id:N}", HomeRowKind.GenreMovies, genre.Name, items, started), true);
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> GenreShowsAsync(int rank)
    {
        if (await _showGenres.Value.ConfigureAwait(false) is not { } genres)
        {
            return ([], false);
        }

        if (rank >= genres.Count || !Guid.TryParse(genres[rank].Id, out var genreId))
        {
            return ([], true);
        }

        var items = await _library.UnwatchedShowsAsync(_user, genreId, GenreItemsAsked, _cancellation).ConfigureAwait(false);
        // Continue Watching lists the episodes of the shows the person is watching.
        var watching = (await _continueWatching.Value.ConfigureAwait(false))
            .SelectMany(item => item.ShowId is { } show ? new[] { item.Id, show } : [item.Id])
            .ToHashSet();
        return (GenreRow($"genre-shows-{genreId:N}", HomeRowKind.GenreShows, genres[rank].Name, items, watching), true);
    }

    /// <summary>A genre's row, as the app's <c>genreRow(_:leavingOut:)</c>: up to <see cref="GenreRowItemCount"/> of
    /// <paramref name="items"/>, leaving out those in <paramref name="leftOut"/> and any watched; none with fewer than
    /// <see cref="HomeRows.MinimumRowCount"/>.</summary>
    private static IReadOnlyList<HomeRow> GenreRow(string id, HomeRowKind kind, string name, IReadOnlyList<LibraryItem> items, IReadOnlySet<Guid> leftOut)
    {
        var shown = items.Where(item => !leftOut.Contains(item.Id) && !item.IsPlayed).Take(GenreRowItemCount).ToList();
        if (shown.Count < HomeRows.MinimumRowCount)
        {
            return [];
        }

        return [new HomeRow { Id = id, Kind = kind, Name = name, Titles = Titles(shown) }];
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> PopularGenreMoviesAsync(int rank)
    {
        var tailored = await _tailored.Value.ConfigureAwait(false);
        if (tailored is null)
        {
            return ([], false);
        }

        if (rank >= tailored.Genres.Count || await _seerrAsk.Value.ConfigureAwait(false) is not { } context || _seerr is null)
        {
            return ([], true);
        }

        var genres = await WithinSeerrTimeout(token => _seerr.MovieGenresNamedAsync(context, tailored.Genres, token)).ConfigureAwait(false);
        if (genres is null)
        {
            return ([], false);
        }

        var asked = genres.Take(HomeRowSource.RequestGenreRowCount).ToList();
        if (rank >= asked.Count)
        {
            return ([], true);
        }

        var genre = asked[rank];
        return await RequestRowAsync(
            $"popular-movies-to-request-{genre.Id}",
            HomeRowKind.PopularGenreMoviesToRequest,
            genre.Name,
            (seerr, seerrContext, token) => seerr.PopularMoviesAsync(seerrContext, genre, RequestRowCount, HomeRows.MinimumRowCount, token)).ConfigureAwait(false);
    }

    /// <summary>One of Seerr's rows to request, as the app's <c>requestRow(find:)</c>: none while Seerr isn't available,
    /// or with fewer than <see cref="HomeRows.MinimumRowCount"/>; not complete if Seerr didn't answer in time.</summary>
    private async Task<(IReadOnlyList<HomeRow>, bool)> RequestRowAsync(
        string id,
        HomeRowKind kind,
        string? name,
        Func<IHomeSeerr, HomeSeerrContext, CancellationToken, Task<IReadOnlyList<HomeTitle>?>> find)
    {
        if (await _seerrAsk.Value.ConfigureAwait(false) is not { } context || _seerr is null)
        {
            return ([], true);
        }

        var titles = await WithinSeerrTimeout(token => find(_seerr, context, token)).ConfigureAwait(false);
        if (titles is null)
        {
            return ([], false);
        }

        var filled = await FilledAsync(titles).ConfigureAwait(false);
        if (filled.Count < HomeRows.MinimumRowCount)
        {
            return ([], true);
        }

        return ([new HomeRow { Id = id, Kind = kind, Name = name, Titles = filled }], true);
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> RecommendationRowsAsync(int chunk)
    {
        var all = await (chunk == 0 ? _leadingRecommendations : _recommendations).Value.ConfigureAwait(false);
        if (all is null)
        {
            return ([], false);
        }

        if (chunk >= HomeRowSource.RecommendationChunkCount)
        {
            return ([], true);
        }

        // Stable, so a kind's rows stay in the server's order.
        var recommendations = all.Take(HomeRowSource.RecommendationRange(chunk))
            .Select((recommendation, offset) => (recommendation, offset))
            .OrderBy(entry => HomeRowSource.TurnKind(entry.recommendation.Reason))
            .ThenBy(entry => entry.offset)
            .Select(entry => entry.recommendation)
            .ToList();
        var (suggestions, isComplete) = await SuggestionsAsync(recommendations).ConfigureAwait(false);
        var rows = recommendations
            .Select((recommendation, index) => RecommendationRow(recommendation, suggestions[index], HomeRowKind.Recommendation))
            .OfType<HomeRow>()
            .ToList();
        return (rows, isComplete);
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> PersonAsync(int rank)
    {
        var tailored = await _tailored.Value.ConfigureAwait(false);
        if (tailored is null)
        {
            return ([], false);
        }

        if (rank >= tailored.People.Count || !Guid.TryParse(tailored.People[rank].PersonId, out var personId))
        {
            return ([], true);
        }

        var person = tailored.People[rank];
        var reason = person.Kind == TasteCreditKind.Director ? HomeRowReason.DirectedBy : HomeRowReason.Starring;
        var recommendation = new LibraryRecommendation(reason, person.Name, null, []);
        // Someone the server recommends movies of this load has their row already: it has the same identifier.
        if (await RecommendsAsync(RecommendationRowId(recommendation)).ConfigureAwait(false))
        {
            return ([], true);
        }

        var kind = person.Kind == TasteCreditKind.Director ? LibraryCreditKind.Director : LibraryCreditKind.Actor;
        var items = await _library.UnwatchedMoviesCreditingAsync(_user, personId, kind, RecommendedMoviesAsked, _cancellation).ConfigureAwait(false);
        recommendation = recommendation with { Items = items };
        var (suggestions, isComplete) = await SuggestionsAsync([recommendation]).ConfigureAwait(false);
        return (RecommendationRow(recommendation, suggestions[0], HomeRowKind.Person) is { } row ? [row] : [], isComplete);
    }

    private async Task<bool> RecommendsAsync(string rowId)
    {
        var leading = await _leadingRecommendations.Value.ConfigureAwait(false);
        if (leading?.Any(recommendation => RecommendationRowId(recommendation) == rowId) == true)
        {
            return true;
        }

        var all = await _recommendations.Value.ConfigureAwait(false);
        return all?.Any(recommendation => RecommendationRowId(recommendation) == rowId) == true;
    }

    /// <summary>The identifier of a recommendation's row, as the app's <c>recommendationRowID(_:)</c>: a movie's by its
    /// identifier, else its name; a person's by name.</summary>
    /// <param name="recommendation">The recommendation.</param>
    /// <returns>Its row's identifier.</returns>
    internal static string RecommendationRowId(LibraryRecommendation recommendation) => recommendation.Reason switch
    {
        HomeRowReason.Watched => $"recommendation-watched-{recommendation.BaselineId?.ToString("N") ?? recommendation.BaselineName}",
        HomeRowReason.Liked => $"recommendation-liked-{recommendation.BaselineId?.ToString("N") ?? recommendation.BaselineName}",
        HomeRowReason.DirectedBy => $"recommendation-director-{recommendation.BaselineName}",
        _ => $"recommendation-actor-{recommendation.BaselineName}",
    };

    /// <summary>
    /// A recommendation's row, as the app's <c>recommendationRow(_:adding:)</c>: up to
    /// <see cref="RecommendedMovieCount"/> movies, the server's the person hasn't watched, then
    /// <paramref name="suggestions"/> (Seerr's) that aren't among its movies by identifier or TMDb ID. Seerr's keep up
    /// to <see cref="SuggestedMovieCount"/> places, and the server's fill the rest; where the server has fewer, more of
    /// Seerr's fill the row. None with fewer than <see cref="HomeRows.MinimumRowCount"/>, Seerr's counted.
    /// </summary>
    /// <param name="recommendation">The recommendation.</param>
    /// <param name="suggestions">Seerr's suggestions for the same reason.</param>
    /// <param name="kind">The row's kind: the server's recommendation, or one of the people who count most with the
    /// person, made as the server's recommendation of their movies is.</param>
    /// <returns>Its row, if it has enough.</returns>
    internal static HomeRow? RecommendationRow(LibraryRecommendation recommendation, IReadOnlyList<HomeTitle> suggestions, HomeRowKind kind)
    {
        var onServer = recommendation.Items.Where(item => !item.IsPlayed).Select(item => item.Title).ToList();
        var beyondServer = Besides(suggestions, recommendation.Items.Select(item => item.Title));
        var suggested = Math.Min(beyondServer.Count, Math.Max(SuggestedMovieCount, RecommendedMovieCount - onServer.Count));
        var titles = onServer.Take(RecommendedMovieCount - suggested).Concat(beyondServer.Take(suggested)).ToList();
        if (titles.Count < HomeRows.MinimumRowCount)
        {
            return null;
        }

        return new HomeRow
        {
            Id = RecommendationRowId(recommendation),
            Kind = kind,
            Name = recommendation.BaselineName,
            Reason = recommendation.Reason,
            ItemId = recommendation.BaselineId?.ToString("N"),
            Titles = titles,
        };
    }

    /// <summary>Those of <paramref name="suggestions"/> not among <paramref name="titles"/> already, by identifier or
    /// TMDb ID, each once, as the app's <c>suggestions(_:besides:)</c>.</summary>
    private static List<HomeTitle> Besides(IEnumerable<HomeTitle> suggestions, IEnumerable<HomeTitle> titles)
    {
        var listed = titles.ToList();
        var ids = listed.Select(title => title.Id).ToHashSet(StringComparer.Ordinal);
        var tmdbIds = listed.Select(title => title.TmdbId).OfType<int>().ToHashSet();
        return [.. suggestions.Where(title => ids.Add(title.Id) && (title.TmdbId is not { } tmdbId || tmdbIds.Add(tmdbId)))];
    }

    /// <summary>Seerr's suggestions for each of <paramref name="recommendations"/>, in their order, and whether Seerr
    /// answered for all of them in time: movies like the one the person watched or likes, or those the person directed
    /// or stars in. None while Seerr isn't available.</summary>
    private async Task<(IReadOnlyList<IReadOnlyList<HomeTitle>> Suggestions, bool IsComplete)> SuggestionsAsync(IReadOnlyList<LibraryRecommendation> recommendations)
    {
        if (recommendations.Count == 0 || await _seerrAsk.Value.ConfigureAwait(false) is not { } context || _seerr is null)
        {
            return ([.. recommendations.Select(_ => (IReadOnlyList<HomeTitle>)[])], true);
        }

        var tmdbIds = await _movieTmdbIds.Value.ConfigureAwait(false);
        var asks = recommendations.Select(recommendation => WithinSeerrTimeout(async token =>
        {
            switch (recommendation.Reason)
            {
                case HomeRowReason.Watched or HomeRowReason.Liked:
                    if (recommendation.BaselineId is not { } movie || tmdbIds?.TryGetValue(movie, out var tmdbId) != true)
                    {
                        return (IReadOnlyList<HomeTitle>?)[];
                    }

                    return await _seerr.SuggestionsLikeMovieAsync(context, tmdbId, SuggestionsAsked, token).ConfigureAwait(false);
                default:
                    if (await _library.PersonTmdbIdAsync(recommendation.BaselineName, token).ConfigureAwait(false) is not { } personId)
                    {
                        return [];
                    }

                    var kind = recommendation.Reason == HomeRowReason.DirectedBy ? SeerrCreditKind.Director : SeerrCreditKind.Actor;
                    return await _seerr.SuggestionsByPersonAsync(context, personId, kind, SuggestionsAsked, token).ConfigureAwait(false);
            }
        })).ToList();
        var found = await Task.WhenAll(asks).ConfigureAwait(false);
        return ([.. found.Select(titles => titles ?? [])], found.All(titles => titles is not null));
    }

    private async Task<(IReadOnlyList<HomeRow>, bool)> CollectionAsync(int rank)
    {
        if (await CollectionBatchAsync(rank / HomeRowSource.CollectionBatchSize).ConfigureAwait(false) is not { } batch)
        {
            return ([], false);
        }

        var index = rank % HomeRowSource.CollectionBatchSize;
        return (index < batch.Rows.Count ? [batch.Rows[index]] : [], batch.IsComplete);
    }

    private Task<CollectionBatch?> CollectionBatchAsync(int batch)
    {
        lock (_batchesLock)
        {
            if (!_collectionBatches.TryGetValue(batch, out var ask))
            {
                ask = Shared(() => FindCollectionBatchAsync(batch));
                _collectionBatches[batch] = ask;
            }

            return ask.Value;
        }
    }

    /// <summary>
    /// The <paramref name="batch"/>th batch of the person's collections' rows, as the app made it while it ranked its
    /// rows: the <see cref="HomeRowSource.CollectionBatchSize"/> added most recently after those of the batches before
    /// it, each with its items in the order they came out, all asked together, those with fewer than
    /// <see cref="CollectionMinimumCount"/> left out, the best suited first (<see cref="HomeRowRanking"/>, which leans
    /// heavily on how recently each was added), the most recently added first of those that suit them alike. None past
    /// a batch that wasn't full, without asking. Not complete if some collection's items couldn't be loaded; null if
    /// the collections couldn't be.
    /// </summary>
    private async Task<CollectionBatch?> FindCollectionBatchAsync(int batch)
    {
        if (batch > 0)
        {
            if (await CollectionBatchAsync(batch - 1).ConfigureAwait(false) is not { } previous)
            {
                return null;
            }

            if (!previous.IsFull)
            {
                return new CollectionBatch([], true, false);
            }
        }

        var size = HomeRowSource.CollectionBatchSize;
        var collections = await _library.CollectionsAsync(_user, batch * size, size, _cancellation).ConfigureAwait(false);
        var items = await Task.WhenAll(collections.Select(async collection =>
        {
            try
            {
                return await _library.CollectionItemsAsync(_user, collection.Id, CollectionItemCount, _cancellation).ConfigureAwait(false);
            }
            catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
            {
                return null;
            }
        })).ConfigureAwait(false);
        var rows = collections.Zip(items)
            .Where(pair => pair.Second is { Count: >= CollectionMinimumCount })
            .Select(pair => new HomeRow
            {
                Id = $"collection-{pair.First.Id:N}",
                Kind = HomeRowKind.Collection,
                Name = pair.First.Name,
                ItemId = pair.First.Id.ToString("N"),
                CollectionAdded = pair.First.DateCreated,
                Titles = Titles(pair.Second!),
            })
            .ToList();
        var ranking = await RankingAsync().ConfigureAwait(false);
        var ranked = rows.Select((row, offset) => (row, offset, score: ranking.Score(row)))
            .OrderByDescending(entry => entry.score)
            .ThenBy(entry => entry.offset)
            .Select(entry => entry.row)
            .ToList();
        return new CollectionBatch(ranked, items.All(found => found is not null), collections.Count == size);
    }

    // MARK: What's shared

    /// <summary>Fills the server's titles Seerr gives (<see cref="IHomeSeerr"/>, the Top 10s' and the rows to request)
    /// from the library, as the person may see them, in their places: one they can't see is left out.</summary>
    private async Task<IReadOnlyList<HomeTitle>> FilledAsync(IReadOnlyList<HomeTitle> titles)
    {
        var onServer = titles.Where(title => title.IsOnServer).Select(title => Guid.TryParse(title.Id, out var id) ? id : Guid.Empty)
            .Where(id => id != Guid.Empty)
            .ToList();
        if (onServer.Count == 0)
        {
            return titles;
        }

        var items = (await _library.ItemsAsync(_user, onServer, _cancellation).ConfigureAwait(false))
            .ToDictionary(item => item.Id.ToString("N"), item => item.Title, StringComparer.Ordinal);
        return [.. titles.Select(title => title.IsOnServer ? items.GetValueOrDefault(title.Id) : title).OfType<HomeTitle>()];
    }

    /// <summary>What <paramref name="find"/> finds within <see cref="SeerrTimeout"/>: null if it failed, Seerr couldn't
    /// say, or it took longer, as the app's <c>withinTimeout(_:)</c>.</summary>
    private async Task<T?> WithinSeerrTimeout<T>(Func<CancellationToken, Task<T?>> find)
        where T : class
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(_cancellation);
        timeout.CancelAfter(SeerrTimeout);
        try
        {
            return await find(timeout.Token).ConfigureAwait(false);
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>The libraries with a Latest row: none if they couldn't be found, which makes the rows not complete.</summary>
    private async Task<IReadOnlyList<LibraryView>> FindLatestLibrariesAsync()
    {
        try
        {
            return await _library.LatestLibrariesAsync(_user, _cancellation).ConfigureAwait(false);
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            Interlocked.Exchange(ref _incomplete, 1);
            return [];
        }
    }

    private async Task<IReadOnlyList<LibraryItem>> FindContinueWatchingAsync()
    {
        var resume = _library.ResumeItemsAsync(_user, ContinueWatchingCount, _cancellation);
        var nextUp = _library.NextUpAsync(_user, ContinueWatchingCount, _cancellation);
        IReadOnlyList<LibraryItem> resumed;
        IReadOnlyList<LibraryItem> next;
        try
        {
            resumed = await resume.ConfigureAwait(false);
            next = await nextUp.ConfigureAwait(false);
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            Interlocked.Exchange(ref _incomplete, 1);
            return [];
        }

        var resumedIds = resumed.Select(item => item.Id).ToHashSet();
        var resumedShows = resumed.Select(item => item.ShowId).OfType<Guid>().ToHashSet();
        return [.. resumed, .. next.Where(item => !resumedIds.Contains(item.Id) && (item.ShowId is not { } show || !resumedShows.Contains(show)))];
    }

    /// <summary>Tailored for You, the genres the person watches movies in most and the people who count most, from the
    /// one <see cref="Taste"/>, as the app's <c>pickTailoredItems(session:)</c>: null if it couldn't be found.</summary>
    private async Task<Tailored?> FindTailoredAsync()
    {
        try
        {
            var watched = await _library.WatchedMoviesAsync(_user, TasteHistoryCount, true, _cancellation).ConfigureAwait(false);
            var taste = new Taste(watched.Select(TasteMovieOf));
            if (taste.IsEmpty)
            {
                return new Tailored(taste, [], [], []);
            }

            var people = taste.LeadingPeople(LeadingPeopleAsked);
            var genres = taste.LeadingGenres(Math.Max(LeadingGenresAsked, HomeRowSource.GenreRowCount));
            var featuring = _library.UnwatchedMoviesFeaturingAsync(_user, people, CandidatesAsked, _cancellation);
            var inGenres = _library.UnwatchedMoviesInGenresAsync(_user, [.. genres.Take(LeadingGenresAsked)], CandidatesAsked, _cancellation);
            var candidates = (await featuring.ConfigureAwait(false)).Concat(await inGenres.ConfigureAwait(false)).ToList();
            var byId = new Dictionary<string, LibraryItem>(StringComparer.Ordinal);
            foreach (var candidate in candidates)
            {
                byId.TryAdd(candidate.Id.ToString("N"), candidate);
            }

            var best = taste.Best(candidates.Select(TasteMovieOf), TailoredCount)
                .Select(movie => byId.GetValueOrDefault(movie.Id))
                .OfType<LibraryItem>()
                .ToList();
            return new Tailored(taste, best, genres, taste.LeadingCredits(HomeRowSource.PersonRowCount));
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>What <see cref="Taste"/> reads of a movie.</summary>
    /// <param name="item">The movie, with its details where they were asked for.</param>
    /// <returns>What it reads.</returns>
    internal static TasteMovie TasteMovieOf(LibraryItem item) => new()
    {
        Id = item.Id.ToString("N"),
        Name = item.Name,
        CommunityRating = item.CommunityRating,
        Genres = item.Genres,
        IsPlayed = item.IsPlayed,
        PlayCount = item.PlayCount,
        LastPlayed = item.LastPlayedDate,
        PlaybackPosition = TimeSpan.FromTicks(item.PlaybackPositionTicks),
        Credits = [.. item.People.Select(person => new TasteCredit(person.PersonId.ToString("N"), person.Name, person.Kind switch
        {
            LibraryCreditKind.Actor => TasteCreditKind.Actor,
            LibraryCreditKind.Director => TasteCreditKind.Director,
            _ => TasteCreditKind.Other,
        }))],
        Studios = item.Studios,
        Audio = item.AudioLanguage is { } language ? [new TasteAudio(language, true)] : [],
    };

    private Task<ShowTaste?> FindShowTasteAsync() => _showTaste.Value;

    private async Task<ShowTaste?> AskShowTasteAsync()
    {
        try
        {
            var episodes = await _library.WatchedEpisodesAsync(_user, ShowHistoryCount, _cancellation).ConfigureAwait(false);
            var shows = new List<Guid>();
            var listed = new HashSet<Guid>();
            foreach (var show in episodes.Select(episode => episode.ShowId).OfType<Guid>())
            {
                if (listed.Add(show))
                {
                    shows.Add(show);
                }
            }

            var genres = shows.Count == 0
                ? new Dictionary<Guid, IReadOnlyList<LibraryGenre>>()
                : await _library.GenresOfAsync(_user, shows, _cancellation).ConfigureAwait(false);
            var byShow = genres.ToDictionary(
                entry => entry.Key.ToString("N"),
                entry => (IReadOnlyList<TasteGenre>)[.. entry.Value.Select(genre => new TasteGenre(genre.Id.ToString("N"), genre.Name))]);
            return new ShowTaste(episodes.Select(episode => new TasteEpisode(episode.ShowId?.ToString("N"), episode.LastPlayedDate)), byShow);
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>The genres the person watches shows in most, most first (<see cref="ShowTaste"/>), up to
    /// <see cref="HomeRowSource.GenreRowCount"/>; null if they couldn't be found.</summary>
    private async Task<IReadOnlyList<TasteGenre>?> FindShowGenresAsync() =>
        (await FindShowTasteAsync().ConfigureAwait(false))?.LeadingGenres(HomeRowSource.GenreRowCount);

    /// <summary>The server's movie genres, by their names folded as the app's <c>MovieRequests.genreKey(_:)</c> folds
    /// them: <see cref="Taste"/> names a genre, and the server finds its movies by its identifier.</summary>
    private async Task<IReadOnlyDictionary<string, LibraryGenre>?> FindMovieGenresAsync()
    {
        try
        {
            var genres = await _library.MovieGenresAsync(_user, _cancellation).ConfigureAwait(false);
            var byName = new Dictionary<string, LibraryGenre>(StringComparer.Ordinal);
            foreach (var genre in genres)
            {
                byName.TryAdd(AdultContent.Folded(genre.Name), genre);
            }

            return byName;
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>The server's recommendations of movies, in the order it took them (<see cref="HomeRowSource.InTurn"/>):
    /// <paramref name="count"/> of them, each of <see cref="RecommendedMoviesAsked"/> movies. Null if they couldn't be
    /// asked.</summary>
    private async Task<IReadOnlyList<LibraryRecommendation>?> FindRecommendationsAsync(int count)
    {
        try
        {
            var recommendations = await _library.MovieRecommendationsAsync(_user, count, RecommendedMoviesAsked, _cancellation).ConfigureAwait(false);
            return HomeRowSource.InTurn(recommendations, recommendation => recommendation.Reason);
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>The TMDb IDs of the movies the person can see, by their identifiers, which the suggestions like a movie
    /// are asked by; null if they couldn't be found.</summary>
    private async Task<IReadOnlyDictionary<Guid, int>?> FindMovieTmdbIdsAsync()
    {
        try
        {
            var context = await _seerrAsk.Value.ConfigureAwait(false);
            var byTmdbId = context?.ServerMovies ?? await _library.MovieTmdbIdsAsync(_user, _cancellation).ConfigureAwait(false);
            var byId = new Dictionary<Guid, int>();
            foreach (var (tmdbId, id) in byTmdbId)
            {
                byId.TryAdd(id, tmdbId);
            }

            return byId;
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !_cancellation.IsCancellationRequested)
        {
            return null;
        }
    }

    /// <summary>Tailored for You's movies, with the taste they're picked by, the genres the person watches movies in
    /// most and the people who count most with them.</summary>
    private sealed record Tailored(Taste Taste, IReadOnlyList<LibraryItem> Items, IReadOnlyList<string> Genres, IReadOnlyList<TasteCredit> People);

    /// <summary>A batch of the person's collections' rows, the best suited first.</summary>
    private sealed record CollectionBatch(IReadOnlyList<HomeRow> Rows, bool IsComplete, bool IsFull);
}
