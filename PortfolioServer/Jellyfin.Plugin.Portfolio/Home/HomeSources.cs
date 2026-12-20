using MediaBrowser.Model.Dto;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>What kind of item a <see cref="LibraryItem"/> is, as far as Home's rows tell them apart.</summary>
internal enum LibraryItemKind
{
    /// <summary>A movie.</summary>
    Movie,

    /// <summary>A show.</summary>
    Series,

    /// <summary>A season of a show.</summary>
    Season,

    /// <summary>An episode of a show.</summary>
    Episode,

    /// <summary>A collection (a box set).</summary>
    BoxSet,

    /// <summary>A music video.</summary>
    MusicVideo,

    /// <summary>Anything else.</summary>
    Other,
}

/// <summary>What someone did on a title, as Home's rows tell them apart.</summary>
internal enum LibraryCreditKind
{
    /// <summary>They're in it.</summary>
    Actor,

    /// <summary>They directed it.</summary>
    Director,

    /// <summary>They wrote it.</summary>
    Writer,

    /// <summary>They produced it.</summary>
    Producer,

    /// <summary>They're a guest star in it.</summary>
    GuestStar,

    /// <summary>Anything else.</summary>
    Other,
}

/// <summary>A genre on the server: its identifier there and its name.</summary>
/// <param name="Id">Its identifier.</param>
/// <param name="Name">Its name.</param>
internal sealed record LibraryGenre(Guid Id, string Name);

/// <summary>Someone credited on a title on the server.</summary>
/// <param name="PersonId">Their identifier, as a person on the server.</param>
/// <param name="Name">Their name.</param>
/// <param name="Kind">What they did on it.</param>
internal sealed record LibraryCredit(Guid PersonId, string Name, LibraryCreditKind Kind);

/// <summary>A library someone can see, with a Latest row.</summary>
/// <param name="Id">Its identifier.</param>
/// <param name="Name">Its name.</param>
/// <param name="CollectionType">What it holds, as Jellyfin names it (<c>movies</c>, <c>tvshows</c>, <c>mixed</c> for
/// none), lowercase.</param>
internal sealed record LibraryView(Guid Id, string Name, string CollectionType);

/// <summary>
/// An item on the server, as Home's rows read it, with someone's own data on it: what the app reads of the same
/// item (<c>MediaItem</c>), as far as Home's rows go.
/// </summary>
internal sealed record LibraryItem
{
    /// <summary>Gets its identifier.</summary>
    public required Guid Id { get; init; }

    /// <summary>Gets its name.</summary>
    public required string Name { get; init; }

    /// <summary>Gets what kind it is.</summary>
    public required LibraryItemKind Kind { get; init; }

    /// <summary>Gets an episode's or a season's show, by its identifier.</summary>
    public Guid? ShowId { get; init; }

    /// <summary>Gets its genres' names.</summary>
    public IReadOnlyList<string> Genres { get; init; } = [];

    /// <summary>Gets its genres, with their identifiers on the server.</summary>
    public IReadOnlyList<LibraryGenre> GenreItems { get; init; } = [];

    /// <summary>Gets who's credited on it, in the server's order. Filled only where it's asked for with its
    /// details.</summary>
    public IReadOnlyList<LibraryCredit> People { get; init; } = [];

    /// <summary>Gets its studios' names. Filled only where it's asked for with its details.</summary>
    public IReadOnlyList<string> Studios { get; init; } = [];

    /// <summary>Gets the language of its default audio track, as the file names it. Filled only where it's asked
    /// for with its details.</summary>
    public string? AudioLanguage { get; init; }

    /// <summary>Gets its community rating, out of 10.</summary>
    public float? CommunityRating { get; init; }

    /// <summary>Gets its critics' score, out of 100.</summary>
    public float? CriticRating { get; init; }

    /// <summary>Gets when it first came out or aired.</summary>
    public DateTimeOffset? PremiereDate { get; init; }

    /// <summary>Gets the year it was made.</summary>
    public int? ProductionYear { get; init; }

    /// <summary>Gets when it was added to the server.</summary>
    public DateTimeOffset? DateCreated { get; init; }

    /// <summary>Gets when the newest item in it was added to the server, for a show its newest episode.</summary>
    public DateTimeOffset? DateLastMediaAdded { get; init; }

    /// <summary>Gets its ID on TMDb, if the server knows it.</summary>
    public int? TmdbId { get; init; }

    /// <summary>Gets a value indicating whether the person has watched it: for a show, all of it.</summary>
    public bool IsPlayed { get; init; }

    /// <summary>Gets how many times the person has played it.</summary>
    public int PlayCount { get; init; }

    /// <summary>Gets when the person last played it.</summary>
    public DateTimeOffset? LastPlayedDate { get; init; }

    /// <summary>Gets a value indicating whether the person marked it as a favorite.</summary>
    public bool IsFavorite { get; init; }

    /// <summary>Gets how far into it the person stopped, in ticks.</summary>
    public long PlaybackPositionTicks { get; init; }

    /// <summary>Gets a value indicating whether it's a show listed among the latest for a season just added to it, which
    /// its card says ("New Season").</summary>
    public bool HasNewSeason { get; init; }

    /// <summary>Gets the title it is in one of Home's rows.</summary>
    public HomeTitle Title => new()
    {
        Id = Id.ToString("N"),
        ShowId = Kind is LibraryItemKind.Episode or LibraryItemKind.Season ? ShowId?.ToString("N") : null,
        IsShow = Kind is LibraryItemKind.Series or LibraryItemKind.Season or LibraryItemKind.Episode,
        IsMovieOrShow = Kind is not (LibraryItemKind.MusicVideo or LibraryItemKind.Other),
        Genres = Genres,
        TmdbId = TmdbId,
        HasNewSeason = HasNewSeason,
    };
}

/// <summary>One of the server's own recommendations of movies, as Jellyfin makes them
/// (<c>ISimilarItemsManager.GetMovieRecommendationsAsync</c>), with why.</summary>
/// <param name="Reason">Why: like a movie watched recently, like one liked, by a director, with an actor.</param>
/// <param name="BaselineName">What it's for: the movie's title, or the person's name.</param>
/// <param name="BaselineId">The movie it's like, where it's like one, by its identifier, if the server could
/// say.</param>
/// <param name="Items">The movies, most recommended first.</param>
internal sealed record LibraryRecommendation(HomeRowReason Reason, string BaselineName, Guid? BaselineId, IReadOnlyList<LibraryItem> Items);

/// <summary>
/// The library, as Home's rows read it for one person: what the app asks the server for, through
/// <c>JellyfinServerClient</c>, read here from Jellyfin's own services, as the endpoints the app asks answer it. Every
/// method answers as that person may see, and reads their own data on each item.
/// </summary>
internal interface IHomeLibrary
{
    /// <summary>The videos the person stopped partway through, most recently watched first, as
    /// <c>/UserItems/Resume</c> answers the app's <c>resumeItems(for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> ResumeItemsAsync(Guid userId, int limit, CancellationToken cancellationToken);

    /// <summary>The next episode of each show the person is watching, the shows watched most recently first,
    /// leaving out episodes they've started, as <c>/Shows/NextUp</c> answers the app's
    /// <c>nextUp(for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> NextUpAsync(Guid userId, int limit, CancellationToken cancellationToken);

    /// <summary>The libraries with a Latest row, in the person's order: theirs, but those they leave out of their
    /// latest items (<c>LatestItemsExcludes</c>) and those of collections, playlists and live TV, as the app's
    /// <c>HomeViewModel.librariesWithLatestRows(_:leavingOut:)</c>.</summary>
    Task<IReadOnlyList<LibraryView>> LatestLibrariesAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>A library's latest, as the app's <c>recentlyAdded(for:in:limit:)</c> asks for them: a show in the
    /// place of its new season or episode, once.</summary>
    Task<IReadOnlyList<LibraryItem>> LatestAsync(Guid userId, LibraryView library, int limit, CancellationToken cancellationToken);

    /// <summary>The person's favorite movies and shows, newest added first, as the app's
    /// <c>favorites(for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> FavoritesAsync(Guid userId, int limit, CancellationToken cancellationToken);

    /// <summary>The movies the person played most recently, most recent first, as the app's
    /// <c>watchedMovies(for:limit:)</c>, or with their details (people, studios, default audio track's language), as
    /// <c>watchedMoviesWithDetails(for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> WatchedMoviesAsync(Guid userId, int limit, bool withDetails, CancellationToken cancellationToken);

    /// <summary>The best-rated movies the person hasn't watched that any of <paramref name="people"/> are credited
    /// on, with their details, as the app's <c>unwatchedMovies(for:featuring:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesFeaturingAsync(Guid userId, IReadOnlyList<string> people, int limit, CancellationToken cancellationToken);

    /// <summary>The best-rated movies the person hasn't watched in any of the genres named, with their details, as
    /// the app's <c>unwatchedMovies(for:inGenres:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesInGenresAsync(Guid userId, IReadOnlyList<string> genres, int limit, CancellationToken cancellationToken);

    /// <summary>The best-rated movies the person hasn't watched in a genre, as the app's
    /// <c>unwatchedMovies(in:for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesInGenreAsync(Guid userId, Guid genreId, int limit, CancellationToken cancellationToken);

    /// <summary>The best-rated movies the person hasn't watched that someone is credited on as a director, or else
    /// as an actor, as the app's <c>unwatchedMovies(crediting:as:for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesCreditingAsync(Guid userId, Guid personId, LibraryCreditKind kind, int limit, CancellationToken cancellationToken);

    /// <summary>The genres of the movies the person can see, as the app's <c>movieGenres(for:)</c>.</summary>
    Task<IReadOnlyList<LibraryGenre>> MovieGenresAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>The episodes the person played most recently, most recent first, as the app's
    /// <c>watchedEpisodes(for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> WatchedEpisodesAsync(Guid userId, int limit, CancellationToken cancellationToken);

    /// <summary>The genres of each of the shows, by its identifier, with their identifiers on the server, as the
    /// app's <c>genres(of:for:)</c>.</summary>
    Task<IReadOnlyDictionary<Guid, IReadOnlyList<LibraryGenre>>> GenresOfAsync(Guid userId, IReadOnlyList<Guid> shows, CancellationToken cancellationToken);

    /// <summary>The best-rated shows the person hasn't watched all of in a genre, as the app's
    /// <c>unwatchedShows(in:for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> UnwatchedShowsAsync(Guid userId, Guid genreId, int limit, CancellationToken cancellationToken);

    /// <summary>The server's recommendations of movies for the person, as Jellyfin makes them for
    /// <c>/Movies/Recommendations</c>, the app's <c>movieRecommendations(for:categoryLimit:itemLimit:)</c>, in
    /// Jellyfin's order, with only movies kept.</summary>
    Task<IReadOnlyList<LibraryRecommendation>> MovieRecommendationsAsync(Guid userId, int categoryLimit, int itemLimit, CancellationToken cancellationToken);

    /// <summary>Part of the person's collections, newest added first, as the app's
    /// <c>collections(for:from:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> CollectionsAsync(Guid userId, int startIndex, int limit, CancellationToken cancellationToken);

    /// <summary>What's in a collection, in the order it came out, as the app's
    /// <c>itemsInReleaseOrder(ofCollection:for:limit:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> CollectionItemsAsync(Guid userId, Guid collectionId, int limit, CancellationToken cancellationToken);

    /// <summary>The movies the person can see that the server knows the TMDb IDs of, by those IDs, as the app's
    /// <c>movieTMDbIDs(for:)</c>.</summary>
    Task<IReadOnlyDictionary<int, Guid>> MovieTmdbIdsAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>The shows the person can see that the server knows the TMDb IDs of, by those IDs, as the app's
    /// <c>showTMDbIDs(for:)</c>.</summary>
    Task<IReadOnlyDictionary<int, Guid>> ShowTmdbIdsAsync(Guid userId, CancellationToken cancellationToken);

    /// <summary>Someone's ID on TMDb, by their name as a person on the server, as the app's
    /// <c>personTMDbID(named:session:)</c>; null if the server knows none, or doesn't know them.</summary>
    Task<int?> PersonTmdbIdAsync(string name, CancellationToken cancellationToken);

    /// <summary>The items with these identifiers that the person can see, in the order asked, as the app's
    /// <c>items(_:session:)</c>.</summary>
    Task<IReadOnlyList<LibraryItem>> ItemsAsync(Guid userId, IReadOnlyList<Guid> ids, CancellationToken cancellationToken);

    /// <summary>The items with these identifiers that the person can see, as the server describes them to the
    /// person's apps, with what the app's cards show (<c>cardFields</c>, <c>cardImageTypes</c>, their own data), in
    /// the order asked.</summary>
    Task<IReadOnlyList<BaseItemDto>> DescribeAsync(Guid userId, IReadOnlyList<Guid> ids, CancellationToken cancellationToken);
}

/// <summary>Who Home's rows from Seerr are for, and what they leave out.</summary>
/// <param name="Account">The person's Seerr account, which Seerr's lists are asked as, so they come in its language
/// and region.</param>
/// <param name="HidesAdultContent">Whether the person hides adult content among Seerr's titles
/// (<c>ProfilePreferences.hidesAdultContent</c>).</param>
/// <param name="ServerMovies">The movies the person can see on the server, by their TMDb IDs.</param>
/// <param name="ServerShows">The shows the person can see on the server, by their TMDb IDs.</param>
/// <param name="Now">Now, as far as what's out at home and what's started airing go.</param>
internal sealed record HomeSeerrContext(
    int Account,
    bool HidesAdultContent,
    IReadOnlyDictionary<int, Guid> ServerMovies,
    IReadOnlyDictionary<int, Guid> ServerShows,
    DateTimeOffset Now);

/// <summary>What a director's or an actor's movies on Seerr are by them as.</summary>
internal enum SeerrCreditKind
{
    /// <summary>They directed them.</summary>
    Director,

    /// <summary>They're in them.</summary>
    Actor,
}

/// <summary>A genre of movies on Seerr: TMDb's identifier and its name.</summary>
/// <param name="Id">TMDb's identifier.</param>
/// <param name="Name">Its name.</param>
internal sealed record SeerrGenre(int Id, string Name);

/// <summary>
/// Seerr, as Home's rows read it: what the app asks of Seerr for Home (<c>MovieRequests</c>), asked here through
/// the plugin's own connection to Seerr, as the person's Seerr account. A title the person can see on the server
/// comes as that item (<see cref="HomeTitle.IsOnServer"/>, its <see cref="HomeTitle.Id"/> the server's), with
/// nothing else of it filled: Home's rows fill it from the library. Each answers null where Seerr couldn't say.
/// </summary>
internal interface IHomeSeerr
{
    /// <summary>The movies trending today, in Seerr's order, as the app's <c>MovieRequests.topMovies(limit:)</c>.</summary>
    Task<IReadOnlyList<HomeTitle>?> TopMoviesAsync(HomeSeerrContext context, int limit, CancellationToken cancellationToken);

    /// <summary>The shows trending today, in Seerr's order, as the app's <c>MovieRequests.topShows(limit:)</c>.</summary>
    Task<IReadOnlyList<HomeTitle>?> TopShowsAsync(HomeSeerrContext context, int limit, CancellationToken cancellationToken);

    /// <summary>Movies beyond the server like the one with this TMDb ID, as the app's
    /// <c>MovieRequests.suggestions(like:limit:)</c>.</summary>
    Task<IReadOnlyList<HomeTitle>?> SuggestionsLikeMovieAsync(HomeSeerrContext context, int tmdbId, int limit, CancellationToken cancellationToken);

    /// <summary>Movies beyond the server by someone, by their TMDb ID, as the app's
    /// <c>MovieRequests.suggestions(by:as:limit:)</c>.</summary>
    Task<IReadOnlyList<HomeTitle>?> SuggestionsByPersonAsync(HomeSeerrContext context, int personTmdbId, SeerrCreditKind kind, int limit, CancellationToken cancellationToken);

    /// <summary>The most popular movies beyond the server, only <paramref name="genre"/>'s if given, as the app's
    /// <c>MovieRequests.popularMoviesToRequest(in:limit:minimum:)</c>.</summary>
    Task<IReadOnlyList<HomeTitle>?> PopularMoviesAsync(HomeSeerrContext context, SeerrGenre? genre, int limit, int minimum, CancellationToken cancellationToken);

    /// <summary>The most popular shows beyond the server, as the app's
    /// <c>MovieRequests.popularShowsToRequest(limit:minimum:)</c>.</summary>
    Task<IReadOnlyList<HomeTitle>?> PopularShowsAsync(HomeSeerrContext context, int limit, int minimum, CancellationToken cancellationToken);

    /// <summary>Seerr's movie genres with these names, matched as the app's <c>MovieRequests.movieGenres(named:)</c>
    /// matches them, in the order named.</summary>
    Task<IReadOnlyList<SeerrGenre>?> MovieGenresNamedAsync(HomeSeerrContext context, IReadOnlyList<string> names, CancellationToken cancellationToken);
}
