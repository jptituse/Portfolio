namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Where some of Home's rows come from, after Continue Watching. Each gives a row, or none, but for a chunk of the
/// server's recommendations, which gives a row for each of them. It follows the app's word for word
/// (<c>HomeViewModel.RowSource</c>, and the order of sources, in PortfolioSharedUI's
/// <c>Home/HomeViewModel+RowSources.swift</c>), so the two are changed together.
/// <para>What it is is its <see cref="Kind"/>, the kind of row it gives; which of its kind is its
/// <see cref="Rank"/>, and, for a Latest row, its library (<see cref="LibraryId"/>). Two sources are the same when
/// all three are.</para>
/// </summary>
internal readonly record struct HomeRowSource
{
    /// <summary>How many of the server's recommendations come first, right after the Top 10s, and how many each
    /// later chunk of them has (<see cref="RecommendationChunkSize"/>), all from one request: Jellyfin takes two like
    /// movies played recently first, then two like movies the profile likes, so the first four are those.</summary>
    internal const int LeadingRecommendationCount = 4;

    /// <summary>How many of the server's recommendations each chunk after the first has.</summary>
    internal const int RecommendationChunkSize = 2;

    /// <summary>How many of the server's recommendations are asked for, at most (mine; more of them is the owner's
    /// call). The first <see cref="LeadingRecommendationCount"/> come right after the Top 10s, and the rest
    /// <see cref="RecommendationChunkSize"/> at a time among the rows further down.</summary>
    internal const int RecommendationCount = 40;

    /// <summary>How many of the genres the profile watches movies in most have a row, at most, and the same for shows:
    /// every genre they watch, up to this many (mine; every genre is the owner's call).</summary>
    internal const int GenreRowCount = 40;

    /// <summary>How many of the genres the profile watches movies in most have a row of Seerr's to request of their
    /// own, at most: every one Seerr has, as for the server's genres.</summary>
    internal const int RequestGenreRowCount = GenreRowCount;

    /// <summary>How many of the directors and actors who count most with the profile have a row of their movies, at
    /// most (mine, and the owner's to change).</summary>
    internal const int PersonRowCount = 20;

    /// <summary>How many of the profile's collections, the most recently added first, have a row, at most: every one,
    /// up to this many (mine; every collection is the owner's call).</summary>
    internal const int CollectionRowLimit = 500;

    /// <summary>How many of the profile's collections are asked for and ranked together (the owner's call, as "ranked
    /// 20 at a time as they're reached").</summary>
    internal const int CollectionBatchSize = 20;

    /// <summary>How many of the profile's collections come before the rows Home takes by turns.</summary>
    private const int LeadingCollectionCount = 2;

    /// <summary>Jellyfin's turn, by kind (<see cref="TurnKind"/>): two like movies played recently, two like movies the
    /// profile likes, a director's, an actor's.</summary>
    private static readonly int[] Turn = [0, 0, 1, 1, 2, 3];

    private HomeRowSource(HomeRowKind kind, int rank = 0, string? libraryId = null)
    {
        Kind = kind;
        Rank = rank;
        LibraryId = libraryId;
    }

    /// <summary>Gets how long the rows of sources that change slowly (<see cref="IsKept"/>) are shown again as Home
    /// loads again, rather than asked for again (mine, and the owner's to change).</summary>
    internal static TimeSpan RowRefreshAfter => TimeSpan.FromMinutes(10);

    /// <summary>Gets Tailored for You.</summary>
    internal static HomeRowSource TailoredForYou => new(HomeRowKind.TailoredForYou);

    /// <summary>Gets the movies trending today, from Seerr.</summary>
    internal static HomeRowSource TopMovies => new(HomeRowKind.TopMovies);

    /// <summary>Gets the shows trending today, from Seerr.</summary>
    internal static HomeRowSource TopShows => new(HomeRowKind.TopShows);

    /// <summary>Gets the movies and shows the profile marked as favorites.</summary>
    internal static HomeRowSource Favorites => new(HomeRowKind.Favorites);

    /// <summary>Gets the most popular movies beyond the server, from Seerr, to request.</summary>
    internal static HomeRowSource PopularMoviesToRequest => new(HomeRowKind.PopularMoviesToRequest);

    /// <summary>Gets the most popular shows beyond the server, from Seerr, to request.</summary>
    internal static HomeRowSource PopularShowsToRequest => new(HomeRowKind.PopularShowsToRequest);

    /// <summary>Gets the sources that come first, whatever the libraries.</summary>
    internal static IReadOnlyList<HomeRowSource> LeadingSources => [TailoredForYou, TopMovies, Recommendations(0)];

    /// <summary>Gets how many chunks the server's recommendations come in: the first
    /// <see cref="LeadingRecommendationCount"/>, then <see cref="RecommendationChunkSize"/> at a time, up to
    /// <see cref="RecommendationCount"/>.</summary>
    internal static int RecommendationChunkCount =>
        1 + ((RecommendationCount - LeadingRecommendationCount + RecommendationChunkSize - 1) / RecommendationChunkSize);

    /// <summary>Gets what kind of row it gives, which is what it is.</summary>
    public HomeRowKind Kind { get; }

    /// <summary>Gets which of its kind it is, from 0: for a chunk of the server's recommendations, which chunk; for a
    /// genre's movies or shows, a person's movies or a genre's popular movies to request, how much the genre or the
    /// person counts with the profile, 0 the most; for a collection, its place among the profile's collections
    /// (<see cref="Collection"/>). 0 for every other kind.</summary>
    public int Rank { get; }

    /// <summary>Gets the library whose latest a Latest row is, by its identifier; none for every other kind.</summary>
    public string? LibraryId { get; }

    /// <summary>Gets a value indicating whether its rows change slowly enough that they're kept for
    /// <see cref="RowRefreshAfter"/> once loaded, and shown again from there as Home loads again, rather than asked
    /// for again: genres, Seerr's rows to request, collections, and the server's recommendations past the first
    /// chunk. The rest are asked for each time, as what they show changes as the profile watches.</summary>
    internal bool IsKept => Kind switch
    {
        HomeRowKind.GenreMovies or HomeRowKind.GenreShows or HomeRowKind.PopularMoviesToRequest or HomeRowKind.PopularShowsToRequest
            or HomeRowKind.PopularGenreMoviesToRequest or HomeRowKind.Person or HomeRowKind.Collection => true,
        HomeRowKind.Recommendation => Rank > 0,
        _ => false,
    };

    /// <summary>Gets a value indicating whether what its rows show follows what the profile watches, so that once
    /// something has played they're asked for again rather than kept: the genres' and people's rows leave out what's
    /// watched, and the server's recommendations follow it.</summary>
    internal bool FollowsWatching =>
        Kind is HomeRowKind.GenreMovies or HomeRowKind.GenreShows or HomeRowKind.Person or HomeRowKind.Recommendation;

    /// <summary>Gets a value indicating whether all it gives are special sections (<see cref="HomeRow.IsSpecialSection"/>),
    /// which need other rows between them.</summary>
    internal bool GivesOnlySpecialSections => Kind is HomeRowKind.TopMovies or HomeRowKind.TopShows or HomeRowKind.Collection;

    /// <summary>Gets how few titles its rows show with at all, so how far one can be cut down to leave out the titles it
    /// shares with the rows just before it, where nothing else can go there (<see cref="HomeRowPlacement.NextToPlace"/>):
    /// a recommendation's, a genre's, a person's and a row to request need <see cref="HomeRows.MinimumRowCount"/>, Your
    /// Favorites and a Latest row one. None for a Top 10 or a collection's row, which are whole as they are: a ranking's
    /// places, and what's in the collection.</summary>
    internal int? FewestToShow => Kind switch
    {
        HomeRowKind.TopMovies or HomeRowKind.TopShows or HomeRowKind.Collection => null,
        HomeRowKind.Latest => 1,
        HomeRowKind.Favorites => HomeRows.FavoritesMinimumCount,
        _ => HomeRows.MinimumRowCount,
    };

    /// <summary>A chunk of the server's recommendations, from one request every chunk shares: the first
    /// <see cref="LeadingRecommendationCount"/> (chunk 0), then <see cref="RecommendationChunkSize"/> at a time
    /// (<see cref="RecommendationRange"/>).</summary>
    /// <param name="chunk">Which chunk, from 0.</param>
    /// <returns>The source.</returns>
    internal static HomeRowSource Recommendations(int chunk) => new(HomeRowKind.Recommendation, chunk);

    /// <summary>A library's latest.</summary>
    /// <param name="libraryId">The library's identifier.</param>
    /// <returns>The source.</returns>
    internal static HomeRowSource Latest(string libraryId) => new(HomeRowKind.Latest, libraryId: libraryId);

    /// <summary>The best-rated movies the profile hasn't watched in the genre that counts <paramref name="rank"/>th
    /// most with them, from 0, as Tailored for You weighs them (<c>Taste</c>).</summary>
    /// <param name="rank">How much the genre counts, 0 the most.</param>
    /// <returns>The source.</returns>
    internal static HomeRowSource GenreMovies(int rank) => new(HomeRowKind.GenreMovies, rank);

    /// <summary>The best-rated shows the profile hasn't watched all of in the genre of shows that counts
    /// <paramref name="rank"/>th most with them (<c>ShowTaste</c>).</summary>
    /// <param name="rank">How much the genre counts, 0 the most.</param>
    /// <returns>The source.</returns>
    internal static HomeRowSource GenreShows(int rank) => new(HomeRowKind.GenreShows, rank);

    /// <summary>The most popular movies beyond the server in the genre that counts <paramref name="rank"/>th most with
    /// the profile among those Seerr has, from Seerr, to request.</summary>
    /// <param name="rank">How much the genre counts, 0 the most.</param>
    /// <returns>The source.</returns>
    internal static HomeRowSource PopularGenreMoviesToRequest(int rank) => new(HomeRowKind.PopularGenreMoviesToRequest, rank);

    /// <summary>The movies the profile hasn't watched of the director or actor who counts <paramref name="rank"/>th
    /// most with them, from 0, as Tailored for You weighs them (<c>Taste.leadingCredits(_:)</c>), the server's, then
    /// Seerr's.</summary>
    /// <param name="rank">How much the person counts, 0 the most.</param>
    /// <returns>The source.</returns>
    internal static HomeRowSource Person(int rank) => new(HomeRowKind.Person, rank);

    /// <summary>The profile's collection that suits them <paramref name="rank"/>th best within its batch of
    /// <see cref="CollectionBatchSize"/>, the most recently added first: rank 0 to 19 are the 20 added most recently,
    /// ranked among themselves (<see cref="HomeRowRanking"/>, which leans heavily on how recently each was added), 20
    /// to 39 the next 20, and so on.</summary>
    /// <param name="rank">Its place.</param>
    /// <returns>The source.</returns>
    internal static HomeRowSource Collection(int rank) => new(HomeRowKind.Collection, rank);

    /// <summary>
    /// Where the rows after Continue Watching come from, in the order they load: Home ranks them in groups of
    /// <see cref="HomeRowPlacement.RankingGroupSize"/> as they load (<see cref="HomeRowPlacement.Placing"/>), so this
    /// order decides which group each is ranked in, and places rows that suit the profile alike, and every row while
    /// Home knows nothing of what they watch:
    /// <list type="number">
    /// <item><description>Tailored for You, the Top 10 Movies, the server's first
    /// <see cref="LeadingRecommendationCount"/> recommendations, and the first of the profile's
    /// collections;</description></item>
    /// <item><description>the latest of each of <paramref name="latestLibraryIds"/>, the Top 10 Shows after the first,
    /// so a few rows come between the two rankings (the owner's ask), and at least one where the server has no
    /// recommendations for the profile, then the second collection;</description></item>
    /// <item><description>Your Favorites;</description></item>
    /// <item><description>by turns, while any are left: a genre's movies, two more of the server's recommendations, a
    /// genre's shows, a director's or an actor's movies, one of Seerr's rows to request (the popular movies, the
    /// popular shows, then each genre's popular movies) and the next collection, so no kind runs on for
    /// long.</description></item>
    /// </list>
    /// Each kind runs on through every genre, person and collection the profile has, up to its bound
    /// (<see cref="GenreRowCount"/>, <see cref="PersonRowCount"/>, <see cref="CollectionRowLimit"/>), and the server's
    /// recommendations to <see cref="RecommendationCount"/>, so Home goes on as far as there are rows to show (the
    /// owner's ask: "a sort of infinite home tab where as we scroll down we request more rows and rank them bellow").
    /// A source past the end of its kind gives nothing, at once.
    /// <para>The collections, the best suited first (<c>rankedCollections(session:)</c>), are among the rest of the
    /// rows (the owner's ask: "intermix the collection rows in home"), and, ranked with them, can come before the Top
    /// 10 Movies, which the owner's earlier "between the top 10 rows and after not before" ruled out before Home ranked
    /// its rows; where among the sources is mine.</para>
    /// <para>A source with nothing to show gives no row, so the next follows on. Four rows come between a Top 10 or a
    /// collection's row and the next, and a row never shares titles with the two before it, so with every source
    /// giving its rows, none sharing titles, and nothing known of the profile, Home goes: Tailored for You, the Top 10
    /// Movies, the server's first four recommendations, the first collection, four more rows, the Top 10 Shows, and so
    /// on, but for Seerr's rows to request, which come after the server's rows loaded with them
    /// (<see cref="HomeRowRanking"/>).</para>
    /// </summary>
    /// <param name="latestLibraryIds">The libraries with a Latest row, in the profile's order, by identifier.</param>
    /// <returns>The sources, in order.</returns>
    internal static IReadOnlyList<HomeRowSource> Sources(IEnumerable<string> latestLibraryIds)
    {
        var latest = latestLibraryIds.Select(Latest).ToList();
        return [.. LeadingSources, Collection(0), .. latest.Take(1), TopShows, Collection(1), .. latest.Skip(1), Favorites, .. MixedSources()];
    }

    /// <summary>Which of the server's recommendations, in the order it took them (<see cref="InTurn"/>), a chunk has: a
    /// range from the start, as <see cref="Enumerable.Take{TSource}(IEnumerable{TSource}, Range)"/> takes it, which
    /// stops where the recommendations do, as the app clamps it to them.</summary>
    /// <param name="chunk">The chunk, from 0.</param>
    /// <returns>Its recommendations' places.</returns>
    /// <exception cref="ArgumentOutOfRangeException">For a chunk past the last
    /// (<see cref="RecommendationChunkCount"/>), whose range would end before it starts, which the app's
    /// <c>Range</c> traps on.</exception>
    internal static Range RecommendationRange(int chunk)
    {
        if (chunk <= 0)
        {
            return 0..LeadingRecommendationCount;
        }

        var start = LeadingRecommendationCount + ((chunk - 1) * RecommendationChunkSize);
        var end = Math.Min(RecommendationCount, start + RecommendationChunkSize);
        ArgumentOutOfRangeException.ThrowIfGreaterThan(start, end, nameof(chunk));
        return start..end;
    }

    /// <summary>The server's recommendations in the order it took them. Jellyfin takes them in turn (two like movies
    /// played recently, two like movies the profile likes, a director's, an actor's), then lists them by kind, so asked
    /// for many at once, its first few would all be of the first kind: taken in turn again, the first
    /// <see cref="LeadingRecommendationCount"/> are the very ones it gives when asked for only that many, and the rest
    /// mix their kinds as they go.</summary>
    /// <typeparam name="T">What a recommendation is.</typeparam>
    /// <param name="recommendations">The recommendations, as the server lists them.</param>
    /// <param name="reason">Why each is recommended.</param>
    /// <returns>Them, in the order it took them.</returns>
    internal static IReadOnlyList<T> InTurn<T>(IReadOnlyList<T> recommendations, Func<T, HomeRowReason> reason)
    {
        var byKind = new List<T>[] { [], [], [], [] };
        foreach (var recommendation in recommendations)
        {
            byKind[TurnKind(reason(recommendation))].Add(recommendation);
        }

        var taken = new int[byKind.Length];
        var ordered = new List<T>(recommendations.Count);
        while (ordered.Count < recommendations.Count)
        {
            foreach (var kind in Turn)
            {
                if (taken[kind] < byKind[kind].Count)
                {
                    ordered.Add(byKind[kind][taken[kind]]);
                    taken[kind] += 1;
                }
            }
        }

        return ordered;
    }

    /// <summary>Where a recommendation's kind comes in Jellyfin's turn, and the order of kind it lists them in.</summary>
    /// <param name="reason">Why it's recommended.</param>
    /// <returns>Its place, from 0.</returns>
    internal static int TurnKind(HomeRowReason reason) => reason switch
    {
        HomeRowReason.Watched => 0,
        HomeRowReason.Liked => 1,
        HomeRowReason.DirectedBy => 2,
        HomeRowReason.Starring => 3,
        _ => throw new ArgumentOutOfRangeException(nameof(reason), reason, null),
    };

    /// <summary>The sources Home takes by turns after Your Favorites, one of each kind a turn.</summary>
    private static List<HomeRowSource> MixedSources()
    {
        List<HomeRowSource>[] kinds =
        [
            [.. Enumerable.Range(0, GenreRowCount).Select(GenreMovies)],
            [.. Enumerable.Range(1, RecommendationChunkCount - 1).Select(Recommendations)],
            [.. Enumerable.Range(0, GenreRowCount).Select(GenreShows)],
            [.. Enumerable.Range(0, PersonRowCount).Select(Person)],
            [PopularMoviesToRequest, PopularShowsToRequest, .. Enumerable.Range(0, RequestGenreRowCount).Select(PopularGenreMoviesToRequest)],
            [.. Enumerable.Range(LeadingCollectionCount, CollectionRowLimit - LeadingCollectionCount).Select(Collection)],
        ];
        var turns = kinds.Max(kind => kind.Count);
        var sources = new List<HomeRowSource>();
        for (var turn = 0; turn < turns; turn++)
        {
            sources.AddRange(kinds.Where(kind => turn < kind.Count).Select(kind => kind[turn]));
        }

        return sources;
    }
}
