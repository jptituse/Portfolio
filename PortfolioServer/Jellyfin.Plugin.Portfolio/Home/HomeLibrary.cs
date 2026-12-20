using System.Globalization;
using Jellyfin.Data;
using Jellyfin.Data.Enums;
using Jellyfin.Database.Implementations.Entities;
using Jellyfin.Database.Implementations.Enums;
using MediaBrowser.Common.Extensions;
using MediaBrowser.Controller.Dto;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.Audio;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.TV;
using MediaBrowser.Model.Dto;
using MediaBrowser.Model.Entities;
using MediaBrowser.Model.Library;
using MediaBrowser.Model.Querying;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Home's reads of the library, made in the server from its own services: each method asks them what the endpoint
/// the app asks today asks them, the same query for the same person, and reads the answer as the app reads that
/// endpoint's.
/// </summary>
/// <remarks>
/// Each query follows Jellyfin 12.4's own handling of its endpoint, as its compiled server has it (12.4's
/// <c>Jellyfin.Api</c>, <c>Emby.Server.Implementations</c>, <c>Jellyfin.Server.Implementations</c> and
/// <c>MediaBrowser.Controller</c>, read as IL, since no copy of its source was at hand), and each method's comment
/// names the controller action it follows. None of it has run against a server. Every item comes with the person's
/// own data on it (as the server's <c>DtoService</c> fills it) and its TMDb ID, whatever the app asks for, and no
/// total count is worked out, which the app never reads.
/// </remarks>
internal sealed class HomeLibrary : IHomeLibrary
{
    /// <summary>How many shows the app asks the genres of at once (<c>showsAskedTogether</c>).</summary>
    internal const int ShowsAskedTogether = 50;

    /// <summary>The fields the app's cards ask for (<c>JellyfinServerClient.cardFields</c>).</summary>
    internal static readonly ItemFields[] CardFields =
        [ItemFields.Overview, ItemFields.Genres, ItemFields.PrimaryImageAspectRatio, ItemFields.DateCreated, ItemFields.ProviderIds];

    /// <summary>The images the app's cards show (<c>JellyfinServerClient.cardImageTypes</c>).</summary>
    internal static readonly ImageType[] CardImageTypes = [ImageType.Primary, ImageType.Thumb, ImageType.Logo, ImageType.Backdrop];

    /// <summary>The fields a taste weighs (<c>JellyfinServerClient.tasteFields</c>).</summary>
    internal static readonly ItemFields[] TasteFields = [ItemFields.Genres, ItemFields.People, ItemFields.Studios, ItemFields.MediaSources];

    private readonly ILibraryManager _libraryManager;
    private readonly IUserManager _userManager;
    private readonly IUserDataManager _userDataManager;
    private readonly IUserViewManager _userViewManager;
    private readonly ISimilarItemsManager _similarItemsManager;
    private readonly ITVSeriesManager _tvSeriesManager;
    private readonly IMediaSourceManager _mediaSourceManager;
    private readonly IDtoService _dtoService;

    /// <summary>Initializes a new instance of the <see cref="HomeLibrary"/> class.</summary>
    /// <param name="libraryManager">The server's library.</param>
    /// <param name="userManager">The server's users.</param>
    /// <param name="userDataManager">What each user has watched, liked and stopped partway through.</param>
    /// <param name="userViewManager">Each user's libraries and latest items.</param>
    /// <param name="similarItemsManager">The server's recommendations.</param>
    /// <param name="tvSeriesManager">The server's next episodes.</param>
    /// <param name="mediaSourceManager">The server's files of each item.</param>
    /// <param name="dtoService">How the server describes items to apps.</param>
    public HomeLibrary(
        ILibraryManager libraryManager,
        IUserManager userManager,
        IUserDataManager userDataManager,
        IUserViewManager userViewManager,
        ISimilarItemsManager similarItemsManager,
        ITVSeriesManager tvSeriesManager,
        IMediaSourceManager mediaSourceManager,
        IDtoService dtoService)
    {
        _libraryManager = libraryManager;
        _userManager = userManager;
        _userDataManager = userDataManager;
        _userViewManager = userViewManager;
        _similarItemsManager = similarItemsManager;
        _tvSeriesManager = tvSeriesManager;
        _mediaSourceManager = mediaSourceManager;
        _dtoService = dtoService;
    }

    /// <summary>
    /// As <c>ItemsController.GetResumeItems</c> (<c>/UserItems/Resume</c>) answers the app: the person's resumable
    /// videos, most recently played first, from every library but those they leave out of their latest items.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> ResumeItemsAsync(Guid userId, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var excluded = user.GetPreferenceValues<Guid>(PreferenceKind.LatestItemExcludes);
        Guid[] ancestorIds = [];
        if (excluded.Length != 0)
        {
            ancestorIds = _libraryManager.GetUserRootFolder().GetChildren(user, true, null)
                .Where(child => child is Folder)
                .Where(child => !excluded.Contains(child.Id))
                .Select(child => child.Id)
                .ToArray();
        }

        var result = _libraryManager.GetItemsResult(new InternalItemsQuery(user)
        {
            OrderBy = [(ItemSortBy.DatePlayed, SortOrder.Descending)],
            IsResumable = true,
            Limit = limit,
            ParentId = Guid.Empty,
            Recursive = true,
            DtoOptions = WithProviderIds(Options(CardFields, true, true, 1, CardImageTypes)),
            MediaTypes = [MediaType.Video],
            IsVirtualItem = false,
            CollapseBoxSetItems = false,
            IncludeOwnedItems = true,
            EnableTotalRecordCount = false,
            AncestorIds = ancestorIds,
            IncludeItemTypes = [],
            ExcludeItemTypes = [],
            ExcludeItemIds = [],
        });
        return Task.FromResult(LibraryItems(result.Items, user));
    }

    /// <summary>
    /// As <c>TvShowsController.GetNextUp</c> (<c>/Shows/NextUp</c>) answers the app, which asks it to leave out
    /// what's been started (<c>enableResumable=false</c>): through <c>ITVSeriesManager.GetNextUp</c>.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> NextUpAsync(Guid userId, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var result = _tvSeriesManager.GetNextUp(
            new NextUpQuery
            {
                Limit = limit,
                User = user,
                EnableTotalRecordCount = false,
                NextUpDateCutoff = DateTime.MinValue,
                EnableResumable = false,
                EnableRewatching = false,
            },
            WithProviderIds(Options(CardFields, true, true, 1, CardImageTypes)));
        return Task.FromResult(LibraryItems(result.Items, user));
    }

    /// <summary>
    /// The person's libraries as <c>UserViewsController.GetUserViews</c> (<c>/UserViews</c>) lists them, through
    /// <c>IUserViewManager.GetUserViews</c>, with what they leave out of their latest items as their
    /// <c>/Users/Me</c> has it (<c>LatestItemsExcludes</c>), kept as the app's
    /// <c>librariesWithLatestRows(_:leavingOut:)</c> keeps them (<see cref="LibrariesWithLatestRows"/>).
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryView>> LatestLibrariesAsync(Guid userId, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var views = _userViewManager.GetUserViews(new UserViewQuery { User = user, IncludeHidden = false, PresetViews = [] });
        var excluded = user.GetPreferenceValues<Guid>(PreferenceKind.LatestItemExcludes);
        var libraries = views.Select(view => new LibraryView(view.Id, view.Name, CollectionTypeName((view as IHasCollectionType)?.CollectionType)));
        return Task.FromResult(LibrariesWithLatestRows(libraries, excluded));
    }

    /// <summary>
    /// As <c>UserLibraryController.GetLatestMedia</c> (<c>/Items/Latest</c>) answers the app, through
    /// <c>IUserViewManager.GetLatestItems</c>, each group listed as its first item or the parent of several
    /// (<see cref="ListedOf{T}"/>), then as the app's <c>recentlyAdded(for:in:limit:)</c> reads it: the shows of
    /// the seasons and episodes asked for together as its <c>/Items?ids=</c> does, each in their place
    /// (<see cref="ShowsInPlaceOfSeasonsAndEpisodes"/>).
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> LatestAsync(Guid userId, LibraryView library, int limit, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(library);
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var groups = _userViewManager.GetLatestItems(
            new LatestItemsQuery
            {
                GroupItems = true,
                IncludeItemTypes = [],
                IsPlayed = user.HidePlayedInLatest ? false : null,
                Limit = limit,
                ParentId = library.Id,
                User = user,
            },
            WithProviderIds(Options([.. CardFields, ItemFields.DateLastMediaAdded], true, true, 1, CardImageTypes)));
        var listedItems = groups
            .Where(group => group.Item2.Count > 0)
            .Select(group => ListedOf(group.Item1, group.Item2, item => item is MusicAlbum))
            .ToList();
        var listed = LibraryItems(listedItems, user);

        var showIds = ShowsToFind(listed);
        var shows = new Dictionary<Guid, LibraryItem>();
        if (showIds.Count > 0)
        {
            var query = IdsQuery(user, showIds, WithProviderIds(Options(CardFields, true, true, 1, CardImageTypes)));
            foreach (var show in LibraryItems(Items(query), user))
            {
                shows.TryAdd(show.Id, show);
            }
        }

        return Task.FromResult(ShowsInPlaceOfSeasonsAndEpisodes(listed, shows));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>favorites(for:limit:)</c>: movies and
    /// shows, recursively, marked favorite, by date added (newest first), then name.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> FavoritesAsync(Guid userId, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = ItemsQuery(user, WithProviderIds(Options(CardFields, true, true, 1, CardImageTypes)));
        query.IncludeItemTypes = [BaseItemKind.Movie, BaseItemKind.Series];
        query.Recursive = true;
        query.IsFavorite = true;
        query.OrderBy = [(ItemSortBy.DateCreated, SortOrder.Descending), (ItemSortBy.SortName, SortOrder.Ascending)];
        query.Limit = limit;
        return Task.FromResult(LibraryItems(Items(query), user));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>watchedMovies(for:limit:)</c>, or with
    /// the fields a taste weighs, its <c>watchedMoviesWithDetails(for:limit:)</c>: movies, recursively, watched, by
    /// date played (most recent first), then name.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> WatchedMoviesAsync(Guid userId, int limit, bool withDetails, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = ItemsQuery(user, WithProviderIds(Options(withDetails ? TasteFields : [], false, true, null, [])));
        query.IncludeItemTypes = [BaseItemKind.Movie];
        query.Recursive = true;
        query.IsPlayed = true;
        query.OrderBy = [(ItemSortBy.DatePlayed, SortOrder.Descending), (ItemSortBy.SortName, SortOrder.Ascending)];
        query.Limit = limit;
        return Task.FromResult(LibraryItems(Items(query), user, withDetails));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>unwatchedMovies(for:featuring:limit:)</c>:
    /// movies, recursively, not watched, crediting any of the people (<c>PersonIds</c>), by community rating (best
    /// first), then name, with the fields a taste weighs. People are given by their identifiers; any that isn't one
    /// is left out (the endpoint turns the whole request away), and none to look for finds nothing, as the app asks
    /// nothing then.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesFeaturingAsync(Guid userId, IReadOnlyList<string> people, int limit, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(people);
        cancellationToken.ThrowIfCancellationRequested();
        var personIds = PersonIdsOf(people);
        if (personIds.Length == 0)
        {
            return Task.FromResult<IReadOnlyList<LibraryItem>>([]);
        }

        var user = UserOf(userId);
        var query = UnwatchedMoviesWithDetailsQuery(user, limit);
        query.PersonIds = personIds;
        return Task.FromResult(LibraryItems(Items(query), user, true));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>unwatchedMovies(for:inGenres:limit:)</c>:
    /// as <see cref="UnwatchedMoviesFeaturingAsync"/>, in any of the genres named (<c>Genres</c>). None to look in
    /// finds nothing, as the app asks nothing then.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesInGenresAsync(Guid userId, IReadOnlyList<string> genres, int limit, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(genres);
        cancellationToken.ThrowIfCancellationRequested();
        if (genres.Count == 0)
        {
            return Task.FromResult<IReadOnlyList<LibraryItem>>([]);
        }

        var user = UserOf(userId);
        var query = UnwatchedMoviesWithDetailsQuery(user, limit);
        query.Genres = [.. genres];
        return Task.FromResult(LibraryItems(Items(query), user, true));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>unwatchedMovies(in:for:limit:)</c>:
    /// movies, recursively, not watched, in the genre (<c>GenreIds</c>), by community rating (best first), then name.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesInGenreAsync(Guid userId, Guid genreId, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = BestRatedQuery(user, BaseItemKind.Movie, limit);
        query.GenreIds = [genreId];
        return Task.FromResult(LibraryItems(Items(query), user));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's
    /// <c>unwatchedMovies(crediting:as:for:limit:)</c>: movies, recursively, not watched, crediting the person
    /// (<c>PersonIds</c>) as a director, or else as an actor (<c>PersonTypes</c>, <see cref="PersonTypesFor"/>), by
    /// community rating (best first), then name.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesCreditingAsync(Guid userId, Guid personId, LibraryCreditKind kind, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = BestRatedQuery(user, BaseItemKind.Movie, limit);
        query.PersonIds = [personId];
        query.PersonTypes = PersonTypesFor(kind);
        return Task.FromResult(LibraryItems(Items(query), user));
    }

    /// <summary>
    /// As <c>GenresController.GetGenres</c> (<c>/Genres</c>) answers the app's <c>genres(in: .kind(.movies))</c>,
    /// which is what the app's movie genres are: the genres of movies, by name, through
    /// <c>ILibraryManager.GetGenres</c>. The endpoint also counts each genre's items, which changes nothing it
    /// lists, and isn't asked here.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryGenre>> MovieGenresAsync(Guid userId, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var result = _libraryManager.GetGenres(new InternalItemsQuery(user)
        {
            ExcludeItemTypes = [],
            IncludeItemTypes = [BaseItemKind.Movie],
            DtoOptions = Options([], true, false, null, []),
            EnableTotalRecordCount = false,
            OrderBy = [(ItemSortBy.SortName, SortOrder.Ascending)],
        });
        IReadOnlyList<LibraryGenre> genres = result.Items
            .Where(genre => genre.Item1?.Name is not null)
            .Select(genre => new LibraryGenre(genre.Item1.Id, genre.Item1.Name))
            .ToList();
        return Task.FromResult(genres);
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>watchedEpisodes(for:limit:)</c>:
    /// episodes, recursively, watched, by date played (most recent first), then name.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> WatchedEpisodesAsync(Guid userId, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = ItemsQuery(user, WithProviderIds(Options([], false, true, null, [])));
        query.IncludeItemTypes = [BaseItemKind.Episode];
        query.Recursive = true;
        query.IsPlayed = true;
        query.OrderBy = [(ItemSortBy.DatePlayed, SortOrder.Descending), (ItemSortBy.SortName, SortOrder.Ascending)];
        query.Limit = limit;
        return Task.FromResult(LibraryItems(Items(query), user));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items?ids=</c>) answers the app's <c>genres(of:for:)</c>, which asks
    /// <see cref="ShowsAskedTogether"/> at a time, as here: each item the person can see, with its genres as
    /// <c>DtoService</c> lists them with their identifiers (<c>GenreItems</c>), those without names left out as the
    /// app leaves them out.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyDictionary<Guid, IReadOnlyList<LibraryGenre>>> GenresOfAsync(Guid userId, IReadOnlyList<Guid> shows, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(shows);
        cancellationToken.ThrowIfCancellationRequested();
        var found = new Dictionary<Guid, IReadOnlyList<LibraryGenre>>();
        if (shows.Count == 0)
        {
            return Task.FromResult<IReadOnlyDictionary<Guid, IReadOnlyList<LibraryGenre>>>(found);
        }

        var user = UserOf(userId);
        foreach (var chunk in shows.Chunk(ShowsAskedTogether))
        {
            cancellationToken.ThrowIfCancellationRequested();
            var query = ItemsQuery(user, Options([ItemFields.Genres], false, false, null, []));
            query.ItemIds = chunk;
            query.CollapseBoxSetItems = false;
            foreach (var item in Items(query))
            {
                found[item.Id] = GenreItemsOf(item.Genres, name => GenreIdOf(name, item));
            }
        }

        return Task.FromResult<IReadOnlyDictionary<Guid, IReadOnlyList<LibraryGenre>>>(found);
    }

    /// <summary>
    /// As <see cref="UnwatchedMoviesInGenreAsync"/>, for shows (<c>/Items</c> for the app's
    /// <c>unwatchedShows(in:for:limit:)</c>): Jellyfin reads a show as not watched while an episode of it isn't.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> UnwatchedShowsAsync(Guid userId, Guid genreId, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = BestRatedQuery(user, BaseItemKind.Series, limit);
        query.GenreIds = [genreId];
        return Task.FromResult(LibraryItems(Items(query), user));
    }

    /// <summary>
    /// As <c>MoviesController.GetMovieRecommendations</c> (<c>/Movies/Recommendations</c>) answers the app, through
    /// <c>ISimilarItemsManager.GetMovieRecommendationsAsync</c> with the card fields, then as the app's
    /// <c>movieRecommendations(for:categoryLimit:itemLimit:)</c> reads it (<see cref="Kept"/>).
    /// </summary>
    /// <inheritdoc />
    public async Task<IReadOnlyList<LibraryRecommendation>> MovieRecommendationsAsync(Guid userId, int categoryLimit, int itemLimit, CancellationToken cancellationToken)
    {
        var user = UserOf(userId);
        var recommendations = await _similarItemsManager.GetMovieRecommendationsAsync(
            user,
            Guid.Empty,
            categoryLimit,
            itemLimit,
            new DtoOptions { Fields = CardFields },
            cancellationToken).ConfigureAwait(false);
        var all = recommendations.SelectMany(recommendation => recommendation.Items ?? []).DistinctBy(item => item.Id).ToList();
        var items = LibraryItems(all, user).ToDictionary(item => item.Id);
        return Kept(recommendations.Select(recommendation => new RecommendationAnswer(
            recommendation.RecommendationType,
            recommendation.BaselineItemName,
            recommendation.CategoryId,
            (recommendation.Items ?? []).Select(item => items[item.Id]).ToList())));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>collections(for:from:limit:)</c>:
    /// collections, recursively, by date added (newest first), then name, from <paramref name="startIndex"/> where
    /// it's past the first.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> CollectionsAsync(Guid userId, int startIndex, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = ItemsQuery(user, WithProviderIds(Options(CardFields, true, false, 1, CardImageTypes)));
        query.IncludeItemTypes = [BaseItemKind.BoxSet];
        query.Recursive = true;
        query.OrderBy = [(ItemSortBy.DateCreated, SortOrder.Descending), (ItemSortBy.SortName, SortOrder.Ascending)];
        query.StartIndex = startIndex > 0 ? startIndex : null;
        query.Limit = limit;
        return Task.FromResult(LibraryItems(Items(query), user));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items?parentId=</c>) answers the app's
    /// <c>itemsInReleaseOrder(ofCollection:for:limit:)</c>: the collection's own items, asked of the collection
    /// itself, not recursively, by premiere date, production year and name. A collection the server doesn't have, or
    /// that the person can't see, has nothing in it here (the endpoint answers 404 or 403).
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> CollectionItemsAsync(Guid userId, Guid collectionId, int limit, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var collection = _libraryManager.GetItemById(collectionId);
        if (collection is null || !collection.IsVisible(user, false))
        {
            return Task.FromResult<IReadOnlyList<LibraryItem>>([]);
        }

        var query = ItemsQuery(user, WithProviderIds(Options(CardFields, true, true, 1, CardImageTypes)));
        query.ParentId = collectionId;
        query.OrderBy = [(ItemSortBy.PremiereDate, SortOrder.Ascending), (ItemSortBy.ProductionYear, SortOrder.Ascending), (ItemSortBy.SortName, SortOrder.Ascending)];
        query.Limit = limit;
        return Task.FromResult(LibraryItems(Items(query, collection as Folder), user));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items</c>) answers the app's <c>movieTMDbIDs(for:)</c>: movies,
    /// recursively, with a TMDb ID (<c>HasTmdbId</c>), by those IDs (<see cref="ByTmdbId"/>).
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyDictionary<int, Guid>> MovieTmdbIdsAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(TmdbIds(userId, BaseItemKind.Movie, cancellationToken));

    /// <summary>As <see cref="MovieTmdbIdsAsync"/>, for shows (the app's <c>showTMDbIDs(for:)</c>).</summary>
    /// <inheritdoc />
    public Task<IReadOnlyDictionary<int, Guid>> ShowTmdbIdsAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult(TmdbIds(userId, BaseItemKind.Series, cancellationToken));

    /// <summary>
    /// As <c>PersonsController.GetPerson</c> (<c>/Persons/{name}</c>) answers the app's
    /// <c>personTMDbID(named:session:)</c>: the person <c>ILibraryManager.GetPerson</c> finds by that name, which the
    /// endpoint describes whoever asks; none is a 404, read by the app as null.
    /// </summary>
    /// <inheritdoc />
    public Task<int?> PersonTmdbIdAsync(string name, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        if (string.IsNullOrEmpty(name))
        {
            return Task.FromResult<int?>(null);
        }

        var person = _libraryManager.GetPerson(name);
        return Task.FromResult(person is null ? null : TmdbIdOf(person.ProviderIds));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items?ids=</c>) answers the app's <c>items(_:session:)</c>, put in the
    /// order asked as the app puts them (<see cref="InOrderAsked{T}"/>).
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<LibraryItem>> ItemsAsync(Guid userId, IReadOnlyList<Guid> ids, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(ids);
        cancellationToken.ThrowIfCancellationRequested();
        if (ids.Count == 0)
        {
            return Task.FromResult<IReadOnlyList<LibraryItem>>([]);
        }

        var user = UserOf(userId);
        var found = Items(IdsQuery(user, ids, WithProviderIds(Options(CardFields, true, true, 1, CardImageTypes))));
        var items = InOrderAsked(ids, found, item => item.Id);
        return Task.FromResult(LibraryItems(items, user));
    }

    /// <summary>
    /// As <c>ItemsController.GetItems</c> (<c>/Items?ids=</c>) answers the app's <c>items(_:session:)</c>, through
    /// <c>IDtoService.GetBaseItemDtos</c> with the same options, in the order asked.
    /// </summary>
    /// <inheritdoc />
    public Task<IReadOnlyList<BaseItemDto>> DescribeAsync(Guid userId, IReadOnlyList<Guid> ids, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(ids);
        cancellationToken.ThrowIfCancellationRequested();
        if (ids.Count == 0)
        {
            return Task.FromResult<IReadOnlyList<BaseItemDto>>([]);
        }

        var user = UserOf(userId);
        var options = WithAllowedTags(user, Options(CardFields, true, true, 1, CardImageTypes));
        var query = IdsQuery(user, ids, options);
        var items = InOrderAsked(ids, Items(query), item => item.Id);
        return Task.FromResult(_dtoService.GetBaseItemDtos(items, options, user, null, false));
    }

    /// <summary>
    /// The kind of row a recommendation is, as the app's <c>Recommendation(_:)</c> reads Jellyfin's
    /// <c>RecommendationType</c>.
    /// </summary>
    /// <param name="type">Jellyfin's kind of recommendation.</param>
    /// <returns>Why the row is there.</returns>
    internal static HomeRowReason ReasonOf(RecommendationType type) => type switch
    {
        RecommendationType.SimilarToRecentlyPlayed => HomeRowReason.Watched,
        RecommendationType.SimilarToLikedItem => HomeRowReason.Liked,
        RecommendationType.HasDirectorFromRecentlyPlayed or RecommendationType.HasLikedDirector => HomeRowReason.DirectedBy,
        RecommendationType.HasActorFromRecentlyPlayed or RecommendationType.HasLikedActor => HomeRowReason.Starring,
        _ => throw new ArgumentOutOfRangeException(nameof(type), type, "Not a kind of recommendation Jellyfin 12.4 makes."),
    };

    /// <summary>What someone did on a title, as Home's rows tell them apart, from Jellyfin's kind of credit.</summary>
    /// <param name="kind">Jellyfin's kind.</param>
    /// <returns>The kind of credit.</returns>
    internal static LibraryCreditKind CreditKindOf(PersonKind kind) => kind switch
    {
        PersonKind.Actor => LibraryCreditKind.Actor,
        PersonKind.Director => LibraryCreditKind.Director,
        PersonKind.Writer => LibraryCreditKind.Writer,
        PersonKind.Producer => LibraryCreditKind.Producer,
        PersonKind.GuestStar => LibraryCreditKind.GuestStar,
        _ => LibraryCreditKind.Other,
    };

    /// <summary>
    /// The credits asked for when someone's movies are asked for as <paramref name="kind"/>, as the app asks
    /// (<c>personTypes</c>): a director's, else an actor's.
    /// </summary>
    /// <param name="kind">The kind of credit.</param>
    /// <returns>Jellyfin's names of the kinds of credit.</returns>
    internal static string[] PersonTypesFor(LibraryCreditKind kind) => [kind == LibraryCreditKind.Director ? "Director" : "Actor"];

    /// <summary>
    /// An item's ID on TMDb among its provider IDs, as the app's <c>tmdbProviderID(in:)</c> reads them: the first
    /// keyed <c>Tmdb</c> whatever its case, if it's a whole number.
    /// </summary>
    /// <param name="providerIds">The item's provider IDs.</param>
    /// <returns>Its TMDb ID, or null.</returns>
    internal static int? TmdbIdOf(IReadOnlyDictionary<string, string>? providerIds)
    {
        if (providerIds is null)
        {
            return null;
        }

        foreach (var (key, value) in providerIds)
        {
            if (string.Equals(key, "Tmdb", StringComparison.OrdinalIgnoreCase))
            {
                return int.TryParse(value, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out var id) ? id : null;
            }
        }

        return null;
    }

    /// <summary>What kind of item Home's rows take an item of Jellyfin's kind for.</summary>
    /// <param name="kind">Jellyfin's kind.</param>
    /// <returns>The kind.</returns>
    internal static LibraryItemKind KindOf(BaseItemKind kind) => kind switch
    {
        BaseItemKind.Movie => LibraryItemKind.Movie,
        BaseItemKind.Series => LibraryItemKind.Series,
        BaseItemKind.Season => LibraryItemKind.Season,
        BaseItemKind.Episode => LibraryItemKind.Episode,
        BaseItemKind.BoxSet => LibraryItemKind.BoxSet,
        BaseItemKind.MusicVideo => LibraryItemKind.MusicVideo,
        _ => LibraryItemKind.Other,
    };

    /// <summary>
    /// A library's collection type as Jellyfin names it to apps (its enum's own lowercase name), or <c>mixed</c> for
    /// none, as the app reads a library with none.
    /// </summary>
    /// <param name="collectionType">The library's collection type.</param>
    /// <returns>Its name.</returns>
    internal static string CollectionTypeName(CollectionType? collectionType) =>
        collectionType?.ToString() ?? "mixed";

    /// <summary>
    /// Whether a library of this kind has a Latest row, as the app's <c>HomeViewModel.hasLatestItems(_:)</c>: all but
    /// collections, playlists and live TV.
    /// </summary>
    /// <param name="collectionType">The library's collection type, as <see cref="CollectionTypeName"/> names it.</param>
    /// <returns>Whether it has one.</returns>
    internal static bool HasLatestItems(string collectionType) =>
        collectionType is not ("boxsets" or "playlists" or "livetv");

    /// <summary>
    /// The libraries with Latest rows, in their order, as the app's <c>librariesWithLatestRows(_:leavingOut:)</c>
    /// keeps them: those not left out of the person's latest items, of a kind with one.
    /// </summary>
    /// <param name="libraries">The person's libraries, in their order.</param>
    /// <param name="leftOut">The libraries they leave out of their latest items.</param>
    /// <returns>The libraries.</returns>
    internal static IReadOnlyList<LibraryView> LibrariesWithLatestRows(IEnumerable<LibraryView> libraries, IReadOnlyCollection<Guid> leftOut) =>
        libraries.Where(library => !leftOut.Contains(library.Id) && HasLatestItems(library.CollectionType)).ToList();

    /// <summary>
    /// What <c>UserLibraryController.GetLatestMedia</c> lists for a group of latest items: the group's parent, where
    /// there is one, with more than one item in it or it's a music album; else its first item.
    /// </summary>
    /// <typeparam name="T">The items.</typeparam>
    /// <param name="parent">The group's parent, if there is one.</param>
    /// <param name="children">The group's items, of which there's at least one.</param>
    /// <param name="isMusicAlbum">Whether an item is a music album.</param>
    /// <returns>What's listed.</returns>
    internal static T ListedOf<T>(T? parent, IReadOnlyList<T> children, Func<T, bool> isMusicAlbum)
        where T : class =>
        parent is not null && (children.Count > 1 || isMusicAlbum(parent)) ? parent : children[0];

    /// <summary>
    /// The shows of the seasons and episodes among <paramref name="listed"/>, each once, in their order, as the app
    /// asks for them together.
    /// </summary>
    /// <param name="listed">The latest items.</param>
    /// <returns>The shows' identifiers.</returns>
    internal static IReadOnlyList<Guid> ShowsToFind(IReadOnlyList<LibraryItem> listed)
    {
        var shows = new List<Guid>();
        foreach (var item in listed)
        {
            if (ListsItsShow(item) && item.ShowId is { } show && !shows.Contains(show))
            {
                shows.Add(show);
            }
        }

        return shows;
    }

    /// <summary>
    /// The latest items with each season and episode in its show's place, once, as the app's
    /// <c>showsInPlaceOfSeasonsAndEpisodes</c>: one whose show the server didn't give stays as it is, and nothing is
    /// listed twice. A show in a season's place has a new season (<see cref="LibraryItem.HasNewSeason"/>), as the app's
    /// <c>MediaItem.hasNewSeason</c> marks it. A show in another's place is dated by what it's listed for
    /// (<see cref="LibraryItem.DateLastMediaAdded"/>: the season's newest episode, else the season's or episode's own
    /// date), as the app dates what it lists.
    /// </summary>
    /// <param name="listed">The latest items, in their order.</param>
    /// <param name="shows">The shows found, by their identifiers.</param>
    /// <returns>The items.</returns>
    internal static IReadOnlyList<LibraryItem> ShowsInPlaceOfSeasonsAndEpisodes(IReadOnlyList<LibraryItem> listed, IReadOnlyDictionary<Guid, LibraryItem> shows)
    {
        var seen = new HashSet<Guid>();
        var items = new List<LibraryItem>();
        foreach (var item in listed)
        {
            if (ListsItsShow(item) && item.ShowId is { } showId && shows.TryGetValue(showId, out var show))
            {
                if (seen.Add(showId))
                {
                    items.Add(show with
                    {
                        DateLastMediaAdded = item.DateLastMediaAdded ?? item.DateCreated,
                        HasNewSeason = item.Kind == LibraryItemKind.Season,
                    });
                }

                continue;
            }

            if (seen.Add(item.Id))
            {
                items.Add(item);
            }
        }

        return items;
    }

    /// <summary>
    /// Who's credited on an item, in the order <c>DtoService.AttachPeople</c> puts them: by their place in the
    /// credits, those without one last, then actors, guest stars, directors, writers, producers and composers, then
    /// everyone else, each kind in the order it came.
    /// </summary>
    /// <param name="people">The item's credits.</param>
    /// <returns>The credits, in order.</returns>
    internal static IReadOnlyList<PersonInfo> PeopleInOrder(IEnumerable<PersonInfo> people) =>
        people.OrderBy(person => person.SortOrder ?? int.MaxValue).ThenBy(person => KindRank(person.Type)).ToList();

    /// <summary>
    /// The language of a file's default audio track, else of its first, as the file names it, as the app reads it
    /// (<c>Taste.traits(_:of:details:)</c>): none if that track names none.
    /// </summary>
    /// <param name="streams">The file's streams.</param>
    /// <returns>The language, or null.</returns>
    internal static string? AudioLanguageOf(IEnumerable<MediaStream> streams)
    {
        var audio = streams.Where(stream => stream.Type == MediaStreamType.Audio).ToList();
        return (audio.FirstOrDefault(stream => stream.IsDefault) ?? audio.FirstOrDefault())?.Language;
    }

    /// <summary>An item's genres with their identifiers, as <c>DtoService.AttachGenreItems</c> lists them: those with names.</summary>
    /// <param name="genres">The genres' names.</param>
    /// <param name="genreId">A genre's identifier, by its name.</param>
    /// <returns>The genres.</returns>
    internal static IReadOnlyList<LibraryGenre> GenreItemsOf(IEnumerable<string>? genres, Func<string, Guid> genreId) =>
        (genres ?? []).Where(name => !string.IsNullOrEmpty(name)).Select(name => new LibraryGenre(genreId(name), name)).ToList();

    /// <summary>An item's studios as <c>DtoService.AttachStudios</c> lists them: those with names.</summary>
    /// <param name="studios">The studios' names.</param>
    /// <returns>The studios.</returns>
    internal static IReadOnlyList<string> StudiosOf(IEnumerable<string>? studios) =>
        (studios ?? []).Where(name => !string.IsNullOrEmpty(name)).ToList();

    /// <summary>The people's identifiers, as the server reads them in a request: any that isn't one left out.</summary>
    /// <param name="people">The identifiers, as text.</param>
    /// <returns>The identifiers.</returns>
    internal static Guid[] PersonIdsOf(IEnumerable<string> people) =>
        people.Select(person => Guid.TryParse(person, out var id) ? id : (Guid?)null).OfType<Guid>().ToArray();

    /// <summary>The items found, in the order asked, as the app puts them: each found item once for each time it's asked.</summary>
    /// <typeparam name="T">The items.</typeparam>
    /// <param name="ids">The identifiers asked for.</param>
    /// <param name="found">The items found.</param>
    /// <param name="idOf">An item's identifier.</param>
    /// <returns>The items.</returns>
    internal static IReadOnlyList<T> InOrderAsked<T>(IReadOnlyList<Guid> ids, IEnumerable<T> found, Func<T, Guid> idOf)
    {
        var byId = new Dictionary<Guid, T>();
        foreach (var item in found)
        {
            byId.TryAdd(idOf(item), item);
        }

        return ids.Where(byId.ContainsKey).Select(id => byId[id]).ToList();
    }

    /// <summary>
    /// The items by their TMDb IDs, of those with one: where two have the same ID, the first listed.
    /// </summary>
    /// <param name="items">The items, with their TMDb IDs.</param>
    /// <returns>The items' identifiers, by TMDb ID.</returns>
    internal static IReadOnlyDictionary<int, Guid> ByTmdbId(IEnumerable<(Guid Id, int? TmdbId)> items)
    {
        var found = new Dictionary<int, Guid>();
        foreach (var (id, tmdbId) in items)
        {
            if (tmdbId is { } tmdb)
            {
                found.TryAdd(tmdb, id);
            }
        }

        return found;
    }

    /// <summary>
    /// The recommendations as the app keeps them (<c>Recommendation(_:)</c>, then each once by its
    /// <c>id</c>): each with a name to say what it's for and at least one movie, only its movies kept; one like a
    /// movie that the same movie has given already, or by someone another has named already, left out.
    /// </summary>
    /// <param name="answers">Jellyfin's recommendations, in its order.</param>
    /// <returns>The recommendations.</returns>
    internal static IReadOnlyList<LibraryRecommendation> Kept(IEnumerable<RecommendationAnswer> answers)
    {
        var listed = new HashSet<(HomeRowReason Reason, string Key)>();
        var kept = new List<LibraryRecommendation>();
        foreach (var answer in answers)
        {
            if (string.IsNullOrEmpty(answer.BaselineName))
            {
                continue;
            }

            var movies = answer.Items.Where(item => item.Kind == LibraryItemKind.Movie).ToList();
            if (movies.Count == 0)
            {
                continue;
            }

            var reason = ReasonOf(answer.Type);
            var isLikeAMovie = reason is HomeRowReason.Watched or HomeRowReason.Liked;
            if (!listed.Add((reason, isLikeAMovie ? answer.CategoryId.ToString("N") : answer.BaselineName)))
            {
                continue;
            }

            Guid? baselineId = isLikeAMovie && answer.CategoryId != Guid.Empty ? answer.CategoryId : null;
            kept.Add(new LibraryRecommendation(reason, answer.BaselineName, baselineId, movies));
        }

        return kept;
    }

    /// <summary>A time the server keeps, which it keeps in UTC, as a moment.</summary>
    /// <param name="value">The time.</param>
    /// <returns>The moment.</returns>
    internal static DateTimeOffset UtcOf(DateTime value) =>
        new(value.Kind == DateTimeKind.Local ? value.ToUniversalTime() : DateTime.SpecifyKind(value, DateTimeKind.Utc));

    /// <summary>
    /// The options a request's fields and image options make, as <c>DtoExtensions.AddAdditionalDtoOptions</c> makes
    /// them: images unless turned off, and the rest only where they're given.
    /// </summary>
    /// <param name="fields">The fields asked for.</param>
    /// <param name="enableImages">Whether images are asked for, if it's said.</param>
    /// <param name="enableUserData">Whether the person's own data is asked for, if it's said.</param>
    /// <param name="imageTypeLimit">How many images of each kind, if it's said.</param>
    /// <param name="imageTypes">The kinds of images asked for, if any are named.</param>
    /// <returns>The options.</returns>
    internal static DtoOptions Options(IReadOnlyList<ItemFields> fields, bool? enableImages, bool? enableUserData, int? imageTypeLimit, IReadOnlyList<ImageType> imageTypes)
    {
        var options = new DtoOptions { Fields = fields, EnableImages = enableImages ?? true };
        if (imageTypeLimit is { } limit)
        {
            options.ImageTypeLimit = limit;
        }

        if (enableUserData is { } userData)
        {
            options.EnableUserData = userData;
        }

        if (imageTypes.Count != 0)
        {
            options.ImageTypes = imageTypes;
        }

        return options;
    }

    /// <summary>
    /// The options with the provider IDs among the fields, so the server reads them with each item, for its TMDb ID.
    /// </summary>
    /// <param name="options">The options.</param>
    /// <returns>The same options.</returns>
    internal static DtoOptions WithProviderIds(DtoOptions options)
    {
        if (!options.ContainsField(ItemFields.ProviderIds))
        {
            options.Fields = [.. options.Fields, ItemFields.ProviderIds];
        }

        return options;
    }

    /// <summary>The rank <c>DtoService.AttachPeople</c> puts a kind of credit at, within a place in the credits.</summary>
    /// <param name="kind">The kind.</param>
    /// <returns>The rank, lowest first.</returns>
    private static int KindRank(PersonKind kind) => kind switch
    {
        PersonKind.Actor => 0,
        PersonKind.GuestStar => 1,
        PersonKind.Director => 2,
        PersonKind.Writer => 3,
        PersonKind.Producer or PersonKind.Composer => 4,
        _ => 10,
    };

    /// <summary>Whether a latest item is listed as its show, as the app's <c>listsItsShow</c>: a season or an episode.</summary>
    /// <param name="item">The item.</param>
    /// <returns>Whether it is.</returns>
    private static bool ListsItsShow(LibraryItem item) => item.Kind is LibraryItemKind.Season or LibraryItemKind.Episode;

    /// <summary>
    /// The options with the tags among the fields where the person may only see what's tagged so, as
    /// <c>ItemsController.GetItems</c> adds them.
    /// </summary>
    /// <param name="user">The person.</param>
    /// <param name="options">The options.</param>
    /// <returns>The same options.</returns>
    private static DtoOptions WithAllowedTags(User user, DtoOptions options)
    {
        if (user.GetPreference(PreferenceKind.AllowedTags).Length != 0 && !options.ContainsField(ItemFields.Tags))
        {
            options.Fields = [.. options.Fields, ItemFields.Tags];
        }

        return options;
    }

    /// <summary>
    /// A query as <c>ItemsController.GetItems</c> starts it for the person (<c>new InternalItemsQuery(user)</c>, which
    /// applies their parental controls), with what it asks to be read.
    /// </summary>
    /// <param name="user">The person.</param>
    /// <param name="options">What's to be read of each item.</param>
    /// <returns>The query.</returns>
    private static InternalItemsQuery ItemsQuery(User user, DtoOptions options) =>
        new(user)
        {
            DtoOptions = WithAllowedTags(user, options),
            ParentId = Guid.Empty,
            EnableTotalRecordCount = false,
        };

    /// <summary>A query for the items with these identifiers, as <c>ItemsController.GetItems</c> makes it with <c>ids</c>.</summary>
    /// <param name="user">The person.</param>
    /// <param name="ids">The identifiers.</param>
    /// <param name="options">What's to be read of each item.</param>
    /// <returns>The query.</returns>
    private static InternalItemsQuery IdsQuery(User user, IReadOnlyList<Guid> ids, DtoOptions options)
    {
        var query = ItemsQuery(user, options);
        query.ItemIds = [.. ids];
        query.CollapseBoxSetItems = false;
        return query;
    }

    /// <summary>The query the app's best-rated rows make: unwatched items of a kind, recursively, by community rating, then name.</summary>
    /// <param name="user">The person.</param>
    /// <param name="kind">The kind of item.</param>
    /// <param name="limit">How many.</param>
    /// <returns>The query.</returns>
    private static InternalItemsQuery BestRatedQuery(User user, BaseItemKind kind, int limit)
    {
        var query = ItemsQuery(user, WithProviderIds(Options(CardFields, true, true, 1, CardImageTypes)));
        query.IncludeItemTypes = [kind];
        query.Recursive = true;
        query.IsPlayed = false;
        query.OrderBy = [(ItemSortBy.CommunityRating, SortOrder.Descending), (ItemSortBy.SortName, SortOrder.Ascending)];
        query.Limit = limit;
        return query;
    }

    /// <summary>The query the app's <c>unwatchedMovieParameters</c> make: as the best rated, with the fields a taste weighs.</summary>
    /// <param name="user">The person.</param>
    /// <param name="limit">How many.</param>
    /// <returns>The query.</returns>
    private static InternalItemsQuery UnwatchedMoviesWithDetailsQuery(User user, int limit)
    {
        var query = BestRatedQuery(user, BaseItemKind.Movie, limit);
        query.DtoOptions = WithAllowedTags(user, Options([.. CardFields, .. TasteFields.Except(CardFields)], true, true, 1, CardImageTypes));
        return query;
    }

    /// <summary>The person, by their identifier.</summary>
    /// <param name="userId">Their identifier.</param>
    /// <returns>The person.</returns>
    /// <exception cref="ResourceNotFoundException">The server has no such person.</exception>
    private User UserOf(Guid userId) =>
        _userManager.GetUserById(userId) ?? throw new ResourceNotFoundException($"No user {userId:N}.");

    /// <summary>
    /// What <c>ItemsController.GetItems</c> asks a folder for: the person's root folder, else the folder asked of
    /// (<c>parentId</c>), with the query's parent let go of, as it lets go of it.
    /// </summary>
    /// <param name="query">The query.</param>
    /// <param name="folder">The folder asked of, if it isn't the root.</param>
    /// <returns>The items.</returns>
    private IReadOnlyList<BaseItem> Items(InternalItemsQuery query, Folder? folder = null)
    {
        query.Parent = null;
        return (folder ?? _libraryManager.GetUserRootFolder()).GetItems(query).Items;
    }

    /// <summary>The TMDb IDs of the items of a kind the person can see, as the app's <c>tmdbIDs(of:for:)</c> asks for them.</summary>
    /// <param name="userId">The person.</param>
    /// <param name="kind">The kind of item.</param>
    /// <param name="cancellationToken">Whether to stop.</param>
    /// <returns>The items' identifiers, by TMDb ID.</returns>
    private IReadOnlyDictionary<int, Guid> TmdbIds(Guid userId, BaseItemKind kind, CancellationToken cancellationToken)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var user = UserOf(userId);
        var query = ItemsQuery(user, Options([ItemFields.ProviderIds], false, false, null, []));
        query.IncludeItemTypes = [kind];
        query.Recursive = true;
        query.HasTmdbId = true;
        return ByTmdbId(Items(query).Select(item => (item.Id, TmdbIdOf(item.ProviderIds))));
    }

    /// <summary>
    /// A genre's identifier, as <c>DtoService.GetGenreId</c> finds it for an item: a music genre's for an item with
    /// music genres, else a genre's.
    /// </summary>
    /// <param name="name">The genre's name.</param>
    /// <param name="item">The item it's a genre of.</param>
    /// <returns>Its identifier.</returns>
    private Guid GenreIdOf(string name, BaseItem item) =>
        item is IHasMusicGenres ? _libraryManager.GetMusicGenreId(name) : _libraryManager.GetGenreId(name);

    /// <summary>The items as Home's rows read them, with the person's own data on each, and their details if asked.</summary>
    /// <param name="items">The items.</param>
    /// <param name="user">The person.</param>
    /// <param name="withDetails">Whether to read who's credited on each, its studios and its audio's language.</param>
    /// <returns>The items, in the same order.</returns>
    private IReadOnlyList<LibraryItem> LibraryItems(IReadOnlyList<BaseItem> items, User user, bool withDetails = false)
    {
        if (items.Count == 0)
        {
            return [];
        }

        var userData = UserDataOf(items, user);
        var details = withDetails ? DetailsOf(items, user) : null;
        return items.Select(item => LibraryItemOf(item, userData.GetValueOrDefault(item.Id), details?.GetValueOrDefault(item.Id))).ToList();
    }

    /// <summary>An item as Home's rows read it.</summary>
    /// <param name="item">The item.</param>
    /// <param name="userData">The person's own data on it, as the server describes it to them.</param>
    /// <param name="details">Who's credited on it, its studios and its audio's language, if they're asked for.</param>
    /// <returns>The item.</returns>
    private LibraryItem LibraryItemOf(BaseItem item, UserItemDataDto? userData, ItemDetails? details) => new()
    {
        Id = item.Id,
        Name = item.Name ?? string.Empty,
        Kind = KindOf(item.GetBaseItemKind()),
        ShowId = item switch
        {
            Episode episode when episode.SeriesId != Guid.Empty => episode.SeriesId,
            Season season when season.SeriesId != Guid.Empty => season.SeriesId,
            _ => null,
        },
        Genres = item.Genres ?? [],
        GenreItems = GenreItemsOf(item.Genres, name => GenreIdOf(name, item)),
        People = details?.People ?? [],
        Studios = details?.Studios ?? [],
        AudioLanguage = details?.AudioLanguage,
        CommunityRating = item.CommunityRating,
        CriticRating = item.CriticRating,
        PremiereDate = item.PremiereDate is { } premiere ? UtcOf(premiere) : null,
        ProductionYear = item.ProductionYear,
        DateCreated = UtcOf(item.DateCreated),
        DateLastMediaAdded = (item as Folder)?.DateLastMediaAdded is { } added ? UtcOf(added) : null,
        TmdbId = TmdbIdOf(item.ProviderIds),
        IsPlayed = userData?.Played ?? false,
        PlayCount = userData?.PlayCount ?? 0,
        LastPlayedDate = userData?.LastPlayedDate is { } played ? UtcOf(played) : null,
        IsFavorite = userData?.IsFavorite ?? false,
        PlaybackPositionTicks = userData?.PlaybackPositionTicks ?? 0,
    };

    /// <summary>
    /// The person's own data on each item, as <c>DtoService.GetBaseItemDtos</c> describes it to them: read for all of
    /// them at once, a folder's watched from what's watched in it (<c>Folder.FillUserDataDtoValues</c>, from
    /// <c>GetPlayedAndTotalCountBatch</c>), and a video's position from whichever of its versions was played last
    /// (<c>VersionResumeData</c>).
    /// </summary>
    /// <param name="items">The items.</param>
    /// <param name="user">The person.</param>
    /// <returns>Their data, by item.</returns>
    private Dictionary<Guid, UserItemDataDto> UserDataOf(IReadOnlyList<BaseItem> items, User user)
    {
        var data = _userDataManager.GetUserDataBatch(items, user);
        var resume = _userDataManager.GetResumeUserDataBatch(items, user);
        var folderIds = items.OfType<Folder>()
            .Where(folder => folder.SupportsUserDataFromChildren && folder.SupportsPlayedStatus)
            .Select(folder => folder.Id)
            .ToList();
        var counts = folderIds.Count > 0 ? _libraryManager.GetPlayedAndTotalCountBatch(folderIds, user) : null;
        var options = new DtoOptions(false);
        var found = new Dictionary<Guid, UserItemDataDto>();
        foreach (var item in items)
        {
            if (found.ContainsKey(item.Id))
            {
                continue;
            }

            if (!data.TryGetValue(item.Id, out var itemData) || itemData is null)
            {
                if (_userDataManager.GetUserDataDto(item, user) is { } described)
                {
                    found[item.Id] = described;
                }

                continue;
            }

            var dto = new UserItemDataDto
            {
                IsFavorite = itemData.IsFavorite,
                Likes = itemData.Likes,
                PlaybackPositionTicks = itemData.PlaybackPositionTicks,
                PlayCount = itemData.PlayCount,
                Rating = itemData.Rating,
                Played = itemData.Played,
                LastPlayedDate = itemData.LastPlayedDate,
                ItemId = item.Id,
                Key = itemData.Key,
            };
            if (item is Folder)
            {
                (int, int)? precomputed = counts is not null && counts.TryGetValue(item.Id, out var count) ? count : null;
                item.FillUserDataDtoValues(dto, itemData, null, user, options, precomputed);
            }
            else if (resume is not null && resume.TryGetValue(item.Id, out var versions) && versions is not null)
            {
                versions.ApplyTo(dto);
            }

            found[item.Id] = dto;
        }

        return found;
    }

    /// <summary>
    /// Who's credited on each item, its studios and its audio's language, as <c>DtoService</c> describes them with
    /// the fields a taste weighs: the people read for all of them at once (<c>GetPeopleByItems</c>), each credited
    /// person's identifier that of the person of that name the person asking can see, else none
    /// (<see cref="Guid.Empty"/>); the audio from the item's first file as <c>GetStaticMediaSources</c> lists them.
    /// </summary>
    /// <param name="items">The items.</param>
    /// <param name="user">The person asking.</param>
    /// <returns>The details, by item.</returns>
    private Dictionary<Guid, ItemDetails> DetailsOf(IReadOnlyList<BaseItem> items, User user)
    {
        var withPeople = items.Where(item => item.SupportsPeople).Select(item => item.Id).Distinct().ToList();
        var people = withPeople.Count > 0 ? _libraryManager.GetPeopleByItems(withPeople) : new Dictionary<Guid, IReadOnlyList<PersonInfo>>();
        var personIds = new Dictionary<string, Guid>(StringComparer.OrdinalIgnoreCase);
        var details = new Dictionary<Guid, ItemDetails>();
        foreach (var item in items)
        {
            if (details.ContainsKey(item.Id))
            {
                continue;
            }

            var credits = (people.TryGetValue(item.Id, out var known) && known is not null ? known : _libraryManager.GetPeople(item))
                .Where(person => person.Name is not null);
            var audio = item is IHasMediaSources
                ? AudioLanguageOf(_mediaSourceManager.GetStaticMediaSources(item, true, user).FirstOrDefault()?.MediaStreams ?? [])
                : null;
            details[item.Id] = new ItemDetails(
                PeopleInOrder(credits).Select(person => new LibraryCredit(PersonIdOf(person.Name, user, personIds), person.Name, CreditKindOf(person.Type))).ToList(),
                StudiosOf(item.Studios),
                audio);
        }

        return details;
    }

    /// <summary>
    /// The identifier of the person of this name, if the person asking can see them, as <c>DtoService.AttachPeople</c>
    /// finds it (<c>ILibraryManager.GetPerson</c>); else none.
    /// </summary>
    /// <param name="name">Their name.</param>
    /// <param name="user">The person asking.</param>
    /// <param name="found">Those found already, by name.</param>
    /// <returns>Their identifier, or <see cref="Guid.Empty"/>.</returns>
    private Guid PersonIdOf(string name, User user, Dictionary<string, Guid> found)
    {
        if (found.TryGetValue(name, out var id))
        {
            return id;
        }

        Person? person;
        try
        {
            person = _libraryManager.GetPerson(name);
        }
        catch (Exception)
        {
            // DtoService takes one it can't read for none.
            person = null;
        }

        id = person is not null && person.IsVisible(user, false) ? person.Id : Guid.Empty;
        found[name] = id;
        return id;
    }

    /// <summary>What's read of an item with its details.</summary>
    /// <param name="People">Who's credited on it, in the server's order.</param>
    /// <param name="Studios">Its studios.</param>
    /// <param name="AudioLanguage">The language of its default audio track.</param>
    private sealed record ItemDetails(IReadOnlyList<LibraryCredit> People, IReadOnlyList<string> Studios, string? AudioLanguage);
}

/// <summary>One of Jellyfin's recommendations as it makes it, its movies read as Home's rows read items.</summary>
/// <param name="Type">Why it's recommended.</param>
/// <param name="BaselineName">What it's for: a movie's title, or a person's name.</param>
/// <param name="CategoryId">The movie or person it's for, by Jellyfin's identifier.</param>
/// <param name="Items">What it recommends, in its order.</param>
internal sealed record RecommendationAnswer(RecommendationType Type, string? BaselineName, Guid CategoryId, IReadOnlyList<LibraryItem> Items);
