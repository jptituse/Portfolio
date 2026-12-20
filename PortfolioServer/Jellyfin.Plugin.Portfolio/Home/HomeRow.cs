using System.Text.Json;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// What one of Home's rows after Continue Watching is, as the app's own (<c>HomeViewModel.RowSource</c> in
/// PortfolioSharedUI): where it comes from, which says how the app titles it, and how few titles it shows with.
/// </summary>
public enum HomeRowKind
{
    /// <summary>Tailored for You: the movies the profile hasn't watched that suit them best (<c>Taste</c>).</summary>
    TailoredForYou,

    /// <summary>The movies trending today, from Seerr: the server's own where it has them.</summary>
    TopMovies,

    /// <summary>The shows trending today, from Seerr.</summary>
    TopShows,

    /// <summary>One of the server's recommendations, with Seerr's suggestions for the same reason after it.</summary>
    Recommendation,

    /// <summary>A library's latest.</summary>
    Latest,

    /// <summary>The movies and shows the profile marked as favorites.</summary>
    Favorites,

    /// <summary>The best-rated movies the profile hasn't watched in a genre they watch.</summary>
    GenreMovies,

    /// <summary>The best-rated shows the profile hasn't watched all of in a genre of shows they watch.</summary>
    GenreShows,

    /// <summary>The movies the profile hasn't watched of a director or an actor who counts with them, the server's,
    /// then Seerr's.</summary>
    Person,

    /// <summary>The most popular movies beyond the server, from Seerr, to request.</summary>
    PopularMoviesToRequest,

    /// <summary>The most popular shows beyond the server, from Seerr, to request.</summary>
    PopularShowsToRequest,

    /// <summary>The most popular movies beyond the server in a genre the profile watches, from Seerr, to
    /// request.</summary>
    PopularGenreMoviesToRequest,

    /// <summary>One of the profile's collections, its items in the order they came out.</summary>
    Collection,
}

/// <summary>Why a recommendation's or a person's movies are in their row, which titles it: "Because You Watched
/// Arrival", "Because You Liked Dune", "Directed by Denis Villeneuve", "Starring Amy Adams".</summary>
public enum HomeRowReason
{
    /// <summary>They're like a movie the profile watched recently.</summary>
    Watched,

    /// <summary>They're like a movie the profile likes.</summary>
    Liked,

    /// <summary>Someone directed them who counts with the profile.</summary>
    DirectedBy,

    /// <summary>Someone stars in them who counts with the profile.</summary>
    Starring,
}

/// <summary>
/// A title in one of Home's rows, as ranking and placing rows read it: an item on the server, or a movie or show
/// beyond it that Seerr suggests.
/// </summary>
internal sealed record HomeTitle
{
    /// <summary>Gets its identifier: a server item's, as Jellyfin writes a <see cref="Guid"/> ("N"), or Seerr's,
    /// as the app makes it (<c>seerr-movie-603</c>, <c>seerr-tv-1396</c>).</summary>
    public required string Id { get; init; }

    /// <summary>Gets an episode's show's identifier: a row of it shows its show, as far as repeats go.</summary>
    public string? ShowId { get; init; }

    /// <summary>Gets a value indicating whether it's on the server: one beyond it is Seerr's.</summary>
    public bool IsOnServer { get; init; } = true;

    /// <summary>Gets a value indicating whether it's a show or an episode, which the profile's taste in shows
    /// weighs, where a movie's is weighed by their taste in movies.</summary>
    public bool IsShow { get; init; }

    /// <summary>Gets a value indicating whether it's a movie or a show (a season, an episode or a collection of
    /// movies counting as one), which the profile's taste speaks for: a music video, or anything else on the
    /// server, isn't, and ranks as such (<see cref="HomeRowRanking.OtherKindWeight"/>). Seerr's titles always
    /// are.</summary>
    public bool IsMovieOrShow { get; init; } = true;

    /// <summary>Gets its genres' names, as the server or Seerr names them.</summary>
    public IReadOnlyList<string> Genres { get; init; } = [];

    /// <summary>Gets its ID on TMDb, where it's known: a movie added to the server since Seerr's suggestions were
    /// matched against it can be both, by the same TMDb ID.</summary>
    public int? TmdbId { get; init; }

    /// <summary>Gets Seerr's own description of one beyond the server, as its lists give it, for the app to draw:
    /// none for one on the server, which the app asks the server for.</summary>
    public JsonElement? Seerr { get; init; }

    /// <summary>Gets a value indicating whether it's a show listed among the latest for a season just added to it
    /// (<see cref="LibraryItem.HasNewSeason"/>).</summary>
    public bool HasNewSeason { get; init; }

    /// <summary>Gets the title it is, as far as repeats between rows go: an episode is its show.</summary>
    public string TitleKey => ShowId ?? Id;
}

/// <summary>
/// One of Home's rows after Continue Watching, as the plugin makes it for someone: what it is, the titles it
/// shows, and what the app titles it by.
/// </summary>
internal sealed record HomeRow
{
    /// <summary>Gets its identifier, the very one the app gives the same row (<c>RelatedMediaGroup.ID</c>), so
    /// the app tells it apart, and keeps its place, as it does its own: <c>tailored-for-you</c>,
    /// <c>top-movies</c>, <c>recommendation-watched-{id}</c>, <c>latest-{library}</c>, <c>favorites</c>,
    /// <c>genre-movies-{genre}</c>, <c>collection-{id}</c>.</summary>
    public required string Id { get; init; }

    /// <summary>Gets what it is.</summary>
    public required HomeRowKind Kind { get; init; }

    /// <summary>Gets the name it's titled by: the genre's, the person's, the library's, the movie a
    /// recommendation is like, or the collection's. None for a row whose title is its kind's alone.</summary>
    public string? Name { get; init; }

    /// <summary>Gets why a recommendation's or a person's movies are in it.</summary>
    public HomeRowReason? Reason { get; init; }

    /// <summary>Gets the item it's of on the server, where it's of one: the movie a recommendation is like, the
    /// library, the genre, the person or the collection.</summary>
    public string? ItemId { get; init; }

    /// <summary>Gets the titles it shows, in order.</summary>
    public IReadOnlyList<HomeTitle> Titles { get; init; } = [];

    /// <summary>Gets when a collection's row's collection was added to the server, which its ranking leans on
    /// heavily.</summary>
    public DateTimeOffset? CollectionAdded { get; init; }

    /// <summary>Gets a value indicating whether it's a special section, which other rows must come between: a Top
    /// 10, or a collection's row (<c>RelatedMediaGroup.Style.isSpecialSection</c>).</summary>
    public bool IsSpecialSection => Kind is HomeRowKind.TopMovies or HomeRowKind.TopShows or HomeRowKind.Collection;

    /// <summary>Gets a value indicating whether it's a Top 10, which Home places by
    /// <see cref="HomeRowPlacement.TopTenLatestPlace"/> at the latest.</summary>
    public bool IsTopTen => Kind is HomeRowKind.TopMovies or HomeRowKind.TopShows;

    /// <summary>Gets how few titles it shows with at all, so how far it can be cut down to leave out the titles it
    /// shares with the rows just before it (<c>RowSource.fewestToShow</c>): one for a Latest row and Your
    /// Favorites, <see cref="HomeRows.MinimumRowCount"/> for the rest, and none for a Top 10 or a collection's
    /// row, which are whole as they are.</summary>
    public int? FewestToShow => Kind switch
    {
        HomeRowKind.TopMovies or HomeRowKind.TopShows or HomeRowKind.Collection => null,
        HomeRowKind.Latest => 1,
        HomeRowKind.Favorites => HomeRows.FavoritesMinimumCount,
        _ => HomeRows.MinimumRowCount,
    };
}

/// <summary>The app's numbers for Home's rows (<c>HomeViewModel</c> in PortfolioSharedUI), which the plugin's rows
/// keep to, so they show as the app's own would. Every one is mine, as the app's are, but for those the app marks
/// the owner's.</summary>
internal static class HomeRows
{
    /// <summary>The fewest titles most rows show with (<c>minimumRowCount</c>, the owner's call).</summary>
    internal const int MinimumRowCount = 6;

    /// <summary>The fewest favorites Your Favorites shows with (<c>favoritesMinimumCount</c>).</summary>
    internal const int FavoritesMinimumCount = 1;
}
