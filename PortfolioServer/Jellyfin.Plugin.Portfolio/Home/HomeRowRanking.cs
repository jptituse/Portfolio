using Jellyfin.Plugin.Portfolio.Seerr;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// How well each of Home's rows after Continue Watching suits the profile, which Home places them by (the owner's
/// ask: "rank by taste with a heavy lean on new collections", "give a higher weight to rows that have more results,
/// but all sections should also be ranked by taste"). It was the app's (<c>HomeRowRanking</c>, in PortfolioSharedUI)
/// until Home's ranking moved to the server, and is the server's alone now:
/// <list type="bullet">
/// <item><description>A title's taste is how much its two strongest genres count with the profile, each from 0 to 1
/// (<c>Taste.genreAffinities</c> for a movie, <c>ShowTaste.genreAffinities</c> for a show or an episode, by name,
/// whatever the case, accents and width), half each, so a title in neither scores 0 (<see cref="Affinity"/>). In a
/// collection's row, it's blended with how recently the collection was added, the recency weighing most
/// (<see cref="CollectionTasteShare"/>), halving every <see cref="CollectionHalfLife"/>.</description></item>
/// <item><description>A title on the server counts from <see cref="OnServerFloor"/> to 1 by its taste, and one beyond
/// it, Seerr's, from 0 to <see cref="BeyondServerCeiling"/> (the owner's ask: "Movies in the jellyfin library should
/// have more weight than seerr movies").</description></item>
/// <item><description>A row's score is its titles', on average, times how full it is (<see cref="SizeWeight"/>): from
/// <see cref="EmptyRowWeight"/> toward 1 at <see cref="FullRowCount"/> titles, so a row with more to choose from
/// counts more. A Top 10 counts as full however many it has (the owner's ask: "give the top 10 sections a little more
/// weight … a top 10 row should count as having a lot of items in it"), since 10 is all it can have: it counted as
/// two thirds full, below a row of Seerr's titles to request of the same taste.</description></item>
/// </list>
/// So a row of the server's titles scores at least <see cref="OnServerFloor"/> times a row of one title's
/// <see cref="SizeWeight"/>, 0.27, above the 0.25 a row of titles beyond it can reach at most, however full and to
/// the profile's taste: Tailored for You never scores below a row to request (the owner's ask: "the weight of we
/// think you'll love this should never be bellow the weight of a movies to request row … our weighting math should
/// never have a result where this happens"), nor does any row of the server's. A row mixing both, as a Top 10 or a
/// recommendation with Seerr's suggestions does, falls between them by its share of each.
/// <para>It knows only genres, the one trait every row's titles carry: the server's own and Seerr's alike. Knowing
/// nothing of the profile's taste, it ranks a row only by its share of titles on the server, so Home keeps its
/// sources' order among the server's rows, those beyond it after them: with no taste to weigh, a fuller row is only a
/// longer one. Every number here is mine.</para>
/// </summary>
internal sealed class HomeRowRanking
{
    /// <summary>How many of a title's genres count, as <c>Taste</c> scores a movie's two strongest.</summary>
    internal const int GenresCounted = 2;

    /// <summary>How many titles make a row full: as many as a row of recommendations aims at
    /// (<c>HomeViewModel.recommendedMovieCount</c>).</summary>
    internal const int FullRowCount = 15;

    /// <summary>How much a row's taste counts with next to nothing in it.</summary>
    internal const double EmptyRowWeight = 0.5;

    /// <summary>How much a title on the server counts in its row, at least, whatever its taste: above what a title
    /// beyond it can (<see cref="BeyondServerCeiling"/>) by enough that a row of one of them,
    /// <see cref="EmptyRowWeight"/> and a fifteenth full, still outscores the fullest row of titles beyond it.</summary>
    internal const double OnServerFloor = 0.5;

    /// <summary>How much a title beyond the server counts in its row, at most, however much it suits the
    /// profile.</summary>
    internal const double BeyondServerCeiling = 0.25;

    /// <summary>How much a collection's titles' taste counts in its score, the rest being how recently it was added:
    /// less than half, for the heavy lean on new collections the owner asked for.</summary>
    internal const double CollectionTasteShare = 0.35;

    /// <summary>How long since a collection was added for its recency to count half as much: 30 days.</summary>
    internal static readonly TimeSpan CollectionHalfLife = TimeSpan.FromDays(30);

    /// <summary>How much each genre the profile watches movies in counts, by <see cref="AdultContent.Folded"/>.</summary>
    private readonly Dictionary<string, double> _movieGenres;

    /// <summary>How much each genre the profile watches shows in counts, the same way.</summary>
    private readonly Dictionary<string, double> _showGenres;

    private readonly DateTimeOffset _now;

    /// <summary>Initializes a new instance of the <see cref="HomeRowRanking"/> class.</summary>
    /// <param name="now">Now, which how recently a collection was added is counted from.</param>
    /// <param name="movieGenres">How much each genre the profile watches movies in counts, by name, 1 for the one that
    /// counts most (<c>Taste.genreAffinities</c>). None knows nothing of their taste in movies.</param>
    /// <param name="showGenres">The same for shows (<c>ShowTaste.genreAffinities</c>).</param>
    internal HomeRowRanking(
        DateTimeOffset now,
        IReadOnlyDictionary<string, double>? movieGenres = null,
        IReadOnlyDictionary<string, double>? showGenres = null)
    {
        _movieGenres = Keyed(movieGenres);
        _showGenres = Keyed(showGenres);
        _now = now;
    }

    /// <summary>Gets a value indicating whether it knows nothing of the profile's taste.</summary>
    internal bool IsEmpty => _movieGenres.Count == 0 && _showGenres.Count == 0;

    /// <summary>How much a title with <paramref name="taste"/>, from 0 to 1, counts in its row: from
    /// <see cref="OnServerFloor"/> to 1 on the server, from 0 to <see cref="BeyondServerCeiling"/> beyond it.</summary>
    /// <param name="taste">How much the title suits the profile, from 0 to 1.</param>
    /// <param name="isOnServer">Whether it's on the server.</param>
    /// <returns>How much it counts.</returns>
    internal static double Weight(double taste, bool isOnServer) =>
        isOnServer ? OnServerFloor + ((1 - OnServerFloor) * taste) : BeyondServerCeiling * taste;

    /// <summary>How much how full <paramref name="row"/> is counts: <see cref="EmptyRowWeight"/> for none, rising evenly
    /// to 1 at <see cref="FullRowCount"/> titles and staying there, and 1 for a Top 10 whatever it has.</summary>
    /// <param name="row">The row.</param>
    /// <returns>How much it counts.</returns>
    internal static double SizeWeight(HomeRow row)
    {
        if (row.Kind is HomeRowKind.TopMovies or HomeRowKind.TopShows)
        {
            return 1;
        }

        var fullness = (double)Math.Min(row.Titles.Count, FullRowCount) / FullRowCount;
        return EmptyRowWeight + ((1 - EmptyRowWeight) * fullness);
    }

    /// <summary>How well <paramref name="row"/> suits the profile, from 0 to 1: 0 for a row with nothing in it.</summary>
    /// <param name="row">The row.</param>
    /// <returns>Its score.</returns>
    internal double Score(HomeRow row)
    {
        if (row.Titles.Count == 0)
        {
            return 0;
        }

        double? recency = row.Kind == HomeRowKind.Collection ? Recency(row.CollectionAdded) : null;
        // Summed in order, as the app sums them.
        var sum = 0.0;
        foreach (var title in row.Titles)
        {
            var affinity = Affinity(title);
            var taste = recency is { } recent ? (CollectionTasteShare * affinity) + ((1 - CollectionTasteShare) * recent) : affinity;
            sum += Weight(taste, title.IsOnServer);
        }

        var mean = sum / row.Titles.Count;
        // With no taste to weigh, a fuller row is only a longer one.
        return IsEmpty ? mean : mean * SizeWeight(row);
    }

    /// <summary>How much <paramref name="title"/>'s two strongest genres count with the profile, half each.</summary>
    /// <param name="title">The title.</param>
    /// <returns>How much they count, from 0 to 1.</returns>
    internal double Affinity(HomeTitle title)
    {
        var genres = title.IsShow ? _showGenres : _movieGenres;
        var strongest = title.Genres
            .Select(AdultContent.Folded)
            .Distinct(StringComparer.Ordinal)
            .Select(key => genres.TryGetValue(key, out var affinity) ? affinity : (double?)null)
            .OfType<double>()
            .OrderDescending()
            .Take(GenresCounted);
        var sum = 0.0;
        foreach (var affinity in strongest)
        {
            sum += affinity;
        }

        return sum / GenresCounted;
    }

    /// <summary>How recently a collection was added: 1 for now, halving every <see cref="CollectionHalfLife"/>, and 0 if
    /// the server doesn't say.</summary>
    /// <param name="added">When it was added to the server.</param>
    /// <returns>How recently, from 0 to 1.</returns>
    internal double Recency(DateTimeOffset? added)
    {
        if (added is not { } date)
        {
            return 0;
        }

        var age = Math.Max(0, (_now - date).TotalSeconds);
        return Math.Pow(0.5, age / CollectionHalfLife.TotalSeconds);
    }

    private static Dictionary<string, double> Keyed(IReadOnlyDictionary<string, double>? affinities)
    {
        var keyed = new Dictionary<string, double>(StringComparer.Ordinal);
        foreach (var (name, affinity) in affinities ?? new Dictionary<string, double>())
        {
            var key = AdultContent.Folded(name);
            keyed[key] = Math.Max(keyed.GetValueOrDefault(key), affinity);
        }

        return keyed;
    }
}
