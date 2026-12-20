using System.Collections.Concurrent;
using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Home;
using MediaBrowser.Model.Dto;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>A library held in memory, as one person may see it, which counts what it's asked.</summary>
internal sealed class FakeHomeLibrary : IHomeLibrary
{
    private readonly ConcurrentDictionary<string, int> _asks = new();

    public List<LibraryItem> Resume { get; } = [];

    public List<LibraryItem> NextUp { get; } = [];

    public List<LibraryView> Libraries { get; } = [];

    public Dictionary<Guid, List<LibraryItem>> Latest { get; } = [];

    public List<LibraryItem> Favorites { get; set; } = [];

    public List<LibraryItem> Watched { get; } = [];

    public List<LibraryItem> Featuring { get; } = [];

    public List<LibraryItem> InGenres { get; } = [];

    public Dictionary<Guid, List<LibraryItem>> InGenre { get; } = [];

    public Dictionary<Guid, List<LibraryItem>> Crediting { get; } = [];

    public List<LibraryGenre> MovieGenres { get; } = [];

    public List<LibraryItem> WatchedEpisodes { get; } = [];

    public Dictionary<Guid, IReadOnlyList<LibraryGenre>> ShowGenres { get; } = [];

    public Dictionary<Guid, List<LibraryItem>> UnwatchedShows { get; } = [];

    public List<LibraryRecommendation> Recommendations { get; } = [];

    public List<LibraryItem> Collections { get; } = [];

    public Dictionary<Guid, List<LibraryItem>> CollectionItems { get; } = [];

    public Dictionary<int, Guid> MovieTmdbIds { get; } = [];

    public Dictionary<int, Guid> ShowTmdbIds { get; } = [];

    public Dictionary<string, int> PersonTmdbIds { get; } = [];

    /// <summary>Gets the items the person can see, by identifier, which <see cref="ItemsAsync"/> and
    /// <see cref="DescribeAsync"/> find.</summary>
    public Dictionary<Guid, LibraryItem> Items { get; } = [];

    public bool FailsRecommendations { get; set; }

    public int Asks(string name) => _asks.GetValueOrDefault(name);

    public static LibraryItem Movie(string name, params string[] genres) => new()
    {
        Id = Guid.NewGuid(),
        Name = name,
        Kind = LibraryItemKind.Movie,
        Genres = genres,
    };

    public static LibraryItem Watch(LibraryItem item, int daysAgo = 1) => item with
    {
        IsPlayed = true,
        PlayCount = 1,
        LastPlayedDate = new DateTimeOffset(2026, 12, 13, 0, 0, 0, TimeSpan.Zero).AddDays(-daysAgo),
    };

    /// <summary>Makes <paramref name="items"/> ones the person can see.</summary>
    public List<LibraryItem> Visible(IEnumerable<LibraryItem> items)
    {
        var list = items.ToList();
        foreach (var item in list)
        {
            Items[item.Id] = item;
        }

        return list;
    }

    public Task<IReadOnlyList<LibraryItem>> ResumeItemsAsync(Guid userId, int limit, CancellationToken cancellationToken) => Answer(Resume.Take(limit));

    public Task<IReadOnlyList<LibraryItem>> NextUpAsync(Guid userId, int limit, CancellationToken cancellationToken) => Answer(NextUp.Take(limit));

    public Task<IReadOnlyList<LibraryView>> LatestLibrariesAsync(Guid userId, CancellationToken cancellationToken)
    {
        Count();
        return Task.FromResult<IReadOnlyList<LibraryView>>([.. Libraries]);
    }

    public Task<IReadOnlyList<LibraryItem>> LatestAsync(Guid userId, LibraryView library, int limit, CancellationToken cancellationToken) =>
        Answer(Latest.GetValueOrDefault(library.Id, []).Take(limit));

    public Task<IReadOnlyList<LibraryItem>> FavoritesAsync(Guid userId, int limit, CancellationToken cancellationToken) => Answer(Favorites.Take(limit));

    public Task<IReadOnlyList<LibraryItem>> WatchedMoviesAsync(Guid userId, int limit, bool withDetails, CancellationToken cancellationToken) =>
        Answer(Watched.Take(limit));

    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesFeaturingAsync(Guid userId, IReadOnlyList<string> people, int limit, CancellationToken cancellationToken) =>
        Answer(Featuring.Take(limit));

    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesInGenresAsync(Guid userId, IReadOnlyList<string> genres, int limit, CancellationToken cancellationToken) =>
        Answer(InGenres.Take(limit));

    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesInGenreAsync(Guid userId, Guid genreId, int limit, CancellationToken cancellationToken) =>
        Answer(InGenre.GetValueOrDefault(genreId, []).Take(limit));

    public Task<IReadOnlyList<LibraryItem>> UnwatchedMoviesCreditingAsync(Guid userId, Guid personId, LibraryCreditKind kind, int limit, CancellationToken cancellationToken) =>
        Answer(Crediting.GetValueOrDefault(personId, []).Take(limit));

    public Task<IReadOnlyList<LibraryGenre>> MovieGenresAsync(Guid userId, CancellationToken cancellationToken)
    {
        Count();
        return Task.FromResult<IReadOnlyList<LibraryGenre>>([.. MovieGenres]);
    }

    public Task<IReadOnlyList<LibraryItem>> WatchedEpisodesAsync(Guid userId, int limit, CancellationToken cancellationToken) => Answer(WatchedEpisodes.Take(limit));

    public Task<IReadOnlyDictionary<Guid, IReadOnlyList<LibraryGenre>>> GenresOfAsync(Guid userId, IReadOnlyList<Guid> shows, CancellationToken cancellationToken)
    {
        Count();
        return Task.FromResult<IReadOnlyDictionary<Guid, IReadOnlyList<LibraryGenre>>>(
            shows.Where(ShowGenres.ContainsKey).ToDictionary(show => show, show => ShowGenres[show]));
    }

    public Task<IReadOnlyList<LibraryItem>> UnwatchedShowsAsync(Guid userId, Guid genreId, int limit, CancellationToken cancellationToken) =>
        Answer(UnwatchedShows.GetValueOrDefault(genreId, []).Take(limit));

    public Task<IReadOnlyList<LibraryRecommendation>> MovieRecommendationsAsync(Guid userId, int categoryLimit, int itemLimit, CancellationToken cancellationToken)
    {
        Count();
        if (FailsRecommendations)
        {
            throw new InvalidOperationException("The library couldn't recommend anything.");
        }

        return Task.FromResult<IReadOnlyList<LibraryRecommendation>>([.. Recommendations.Take(categoryLimit)]);
    }

    public Task<IReadOnlyList<LibraryItem>> CollectionsAsync(Guid userId, int startIndex, int limit, CancellationToken cancellationToken) =>
        Answer(Collections.Skip(startIndex).Take(limit));

    public Task<IReadOnlyList<LibraryItem>> CollectionItemsAsync(Guid userId, Guid collectionId, int limit, CancellationToken cancellationToken) =>
        Answer(CollectionItems.GetValueOrDefault(collectionId, []).Take(limit));

    public Task<IReadOnlyDictionary<int, Guid>> MovieTmdbIdsAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyDictionary<int, Guid>>(new Dictionary<int, Guid>(MovieTmdbIds));

    public Task<IReadOnlyDictionary<int, Guid>> ShowTmdbIdsAsync(Guid userId, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyDictionary<int, Guid>>(new Dictionary<int, Guid>(ShowTmdbIds));

    public Task<int?> PersonTmdbIdAsync(string name, CancellationToken cancellationToken) =>
        Task.FromResult(PersonTmdbIds.TryGetValue(name, out var id) ? id : (int?)null);

    public Task<IReadOnlyList<LibraryItem>> ItemsAsync(Guid userId, IReadOnlyList<Guid> ids, CancellationToken cancellationToken) =>
        Answer(ids.Where(Items.ContainsKey).Select(id => Items[id]));

    public Task<IReadOnlyList<BaseItemDto>> DescribeAsync(Guid userId, IReadOnlyList<Guid> ids, CancellationToken cancellationToken)
    {
        Count();
        return Task.FromResult<IReadOnlyList<BaseItemDto>>([.. ids.Where(Items.ContainsKey).Select(id => new BaseItemDto { Id = id, Name = Items[id].Name })]);
    }

    private Task<IReadOnlyList<LibraryItem>> Answer(IEnumerable<LibraryItem> items, [System.Runtime.CompilerServices.CallerMemberName] string name = "")
    {
        Count(name);
        return Task.FromResult<IReadOnlyList<LibraryItem>>([.. items]);
    }

    private void Count([System.Runtime.CompilerServices.CallerMemberName] string name = "") => _asks.AddOrUpdate(name, 1, (_, count) => count + 1);
}

/// <summary>Seerr's lists, as a test gives them: null for a list Seerr couldn't say.</summary>
internal sealed class FakeHomeSeerr : IHomeSeerr
{
    public IReadOnlyList<HomeTitle>? TopMovies { get; set; } = [];

    public IReadOnlyList<HomeTitle>? TopShows { get; set; } = [];

    public Dictionary<int, IReadOnlyList<HomeTitle>> LikeMovie { get; } = [];

    public Dictionary<int, IReadOnlyList<HomeTitle>> ByPerson { get; } = [];

    public IReadOnlyList<HomeTitle>? PopularMovies { get; set; } = [];

    public IReadOnlyList<HomeTitle>? PopularShows { get; set; } = [];

    public List<HomeSeerrContext> Contexts { get; } = [];

    public static HomeTitle Movie(int tmdbId, string title) => new()
    {
        Id = $"seerr-movie-{tmdbId}",
        IsOnServer = false,
        TmdbId = tmdbId,
        Seerr = JsonSerializer.SerializeToElement(new { id = tmdbId, title, mediaType = "movie" }),
    };

    public Task<IReadOnlyList<HomeTitle>?> TopMoviesAsync(HomeSeerrContext context, int limit, CancellationToken cancellationToken) => Answer(context, TopMovies);

    public Task<IReadOnlyList<HomeTitle>?> TopShowsAsync(HomeSeerrContext context, int limit, CancellationToken cancellationToken) => Answer(context, TopShows);

    public Task<IReadOnlyList<HomeTitle>?> SuggestionsLikeMovieAsync(HomeSeerrContext context, int tmdbId, int limit, CancellationToken cancellationToken) =>
        Answer(context, LikeMovie.GetValueOrDefault(tmdbId, []));

    public Task<IReadOnlyList<HomeTitle>?> SuggestionsByPersonAsync(HomeSeerrContext context, int personTmdbId, SeerrCreditKind kind, int limit, CancellationToken cancellationToken) =>
        Answer(context, ByPerson.GetValueOrDefault(personTmdbId, []));

    public Task<IReadOnlyList<HomeTitle>?> PopularMoviesAsync(HomeSeerrContext context, SeerrGenre? genre, int limit, int minimum, CancellationToken cancellationToken) =>
        Answer(context, PopularMovies);

    public Task<IReadOnlyList<HomeTitle>?> PopularShowsAsync(HomeSeerrContext context, int limit, int minimum, CancellationToken cancellationToken) =>
        Answer(context, PopularShows);

    public Task<IReadOnlyList<SeerrGenre>?> MovieGenresNamedAsync(HomeSeerrContext context, IReadOnlyList<string> names, CancellationToken cancellationToken) =>
        Task.FromResult<IReadOnlyList<SeerrGenre>?>([.. names.Select((name, index) => new SeerrGenre(index + 1, name))]);

    private Task<IReadOnlyList<HomeTitle>?> Answer(HomeSeerrContext context, IReadOnlyList<HomeTitle>? titles)
    {
        lock (Contexts)
        {
            Contexts.Add(context);
        }

        return Task.FromResult(titles);
    }
}
