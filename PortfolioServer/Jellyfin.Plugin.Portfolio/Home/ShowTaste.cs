namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>A genre, as the app's <c>Genre</c> has it: equal to another with the same identifier and name, as
/// the app's Swift strings are equal (<see cref="AppStringComparer"/>).</summary>
/// <param name="Id">Its identifier on the server.</param>
/// <param name="Name">Its name, such as "Drama".</param>
internal sealed record TasteGenre(string Id, string Name)
{
    /// <summary>Whether <paramref name="other"/> is the same genre: the same identifier and name.</summary>
    /// <param name="other">The other genre.</param>
    /// <returns>Whether it's the same.</returns>
    public bool Equals(TasteGenre? other) =>
        other is not null
        && AppStringComparer.Canonical.Equals(Id, other.Id)
        && AppStringComparer.Canonical.Equals(Name, other.Name);

    /// <summary>A hash that's the same for the same genre.</summary>
    /// <returns>Its hash.</returns>
    public override int GetHashCode() =>
        HashCode.Combine(AppStringComparer.Canonical.GetHashCode(Id), AppStringComparer.Canonical.GetHashCode(Name));
}

/// <summary>An episode someone has played, as <see cref="ShowTaste"/> reads it: what the app's <c>ShowTaste</c>
/// reads of its <c>MediaItem</c>.</summary>
/// <param name="ShowId">Its show's identifier on the server (the app's <c>EpisodeInfo.seriesID</c>), if the server
/// says.</param>
/// <param name="LastPlayed">When the profile last started playing it, if the server says.</param>
internal sealed record TasteEpisode(string? ShowId, DateTimeOffset? LastPlayed);

/// <summary>
/// The genres a profile watches shows in most, from the episodes they've played most recently: Home has a row of the
/// best-rated shows in each.
/// </summary>
/// <remarks>
/// <para>
/// This follows the app's <c>ShowTaste</c> (in PortfolioShared's Recommendations) word for word, and its tests are
/// the app's <c>ShowTasteTests</c>: change one and change the other. Its numbers are the app's.
/// </para>
/// <list type="bullet">
/// <item><description>Each show counts half as much for each <see cref="Taste.HalfLife"/> its last episode played
/// was played before the most recent play, as a watched movie does in <see cref="Taste"/>, and once more for each
/// doubling of how many of its episodes are among those played: a show they're working through counts more than one
/// they tried.</description></item>
/// <item><description>A genre counts as much as the shows in it, added up. They're the shows' own genres, with the
/// server's identifiers for them: a server can name shows' genres apart from movies' ("Sci-Fi &amp; Fantasy" for
/// "Science Fiction"), so the shows' are what find more shows.</description></item>
/// </list>
/// </remarks>
internal sealed class ShowTaste
{
    /// <summary>How much each genre counts.</summary>
    private readonly Dictionary<TasteGenre, double> _affinities;

    /// <summary>Initializes a new instance of the <see cref="ShowTaste"/> class.</summary>
    /// <param name="episodes">The episodes they've played, each with its show and when it was played. One without
    /// a show is left out.</param>
    /// <param name="genres">Each show's genres, by the show's identifier.</param>
    internal ShowTaste(IEnumerable<TasteEpisode> episodes, IReadOnlyDictionary<string, IReadOnlyList<TasteGenre>> genres)
    {
        var played = episodes.ToList();
        var newest = played.Max(episode => episode.LastPlayed);
        var oldest = played.Min(episode => episode.LastPlayed);
        var shows = new Dictionary<string, (DateTimeOffset? LastPlayed, int Episodes)>(AppStringComparer.Canonical);
        foreach (var episode in played)
        {
            if (episode.ShowId is not { } show)
            {
                continue;
            }

            var known = shows.GetValueOrDefault(show);
            shows[show] = (Later(known.LastPlayed, episode.LastPlayed), known.Episodes + 1);
        }

        var showGenres = new Dictionary<string, IReadOnlyList<TasteGenre>>(AppStringComparer.Canonical);
        foreach (var (show, itsGenres) in genres)
        {
            showGenres.TryAdd(show, itsGenres);
        }

        _affinities = new Dictionary<TasteGenre, double>();
        foreach (var (show, watched) in shows)
        {
            var recency = 1.0;
            if (newest is { } newestPlay && (watched.LastPlayed ?? oldest) is { } lastPlayed)
            {
                recency = Math.Pow(0.5, Math.Max(0, (newestPlay - lastPlayed).TotalSeconds) / Taste.HalfLife.TotalSeconds);
            }

            var weight = recency * (1 + Math.Log2(watched.Episodes));
            foreach (var genre in (showGenres.GetValueOrDefault(show) ?? []).ToHashSet())
            {
                _affinities[genre] = _affinities.GetValueOrDefault(genre) + weight;
            }
        }
    }

    /// <summary>Gets a value indicating whether it knows nothing of the profile: they haven't watched an episode of a
    /// show with a genre.</summary>
    internal bool IsEmpty => _affinities.Count == 0;

    /// <summary>Gets how much each genre the profile watches shows in counts with them, by name: 1 for the one that
    /// counts most, as <see cref="Taste.GenreAffinities"/>. Home ranks its rows by it.</summary>
    internal IReadOnlyDictionary<string, double> GenreAffinities
    {
        get
        {
            var byName = new Dictionary<string, double>(AppStringComparer.Canonical);
            var most = _affinities.Count == 0 ? 0 : _affinities.Values.Max();
            if (!(most > 0))
            {
                return byName;
            }

            foreach (var (genre, affinity) in _affinities)
            {
                byName[genre.Name] = Math.Max(byName.GetValueOrDefault(genre.Name), affinity / most);
            }

            return byName;
        }
    }

    /// <summary>The genres that count most with the profile, most first, then in order of name: up to
    /// <paramref name="count"/>.</summary>
    /// <param name="count">The most to give.</param>
    /// <returns>The genres.</returns>
    internal IReadOnlyList<TasteGenre> LeadingGenres(int count)
    {
        var sorted = _affinities.ToList();
        sorted.Sort((first, second) =>
        {
            if (first.Value != second.Value)
            {
                return first.Value > second.Value ? -1 : 1;
            }

            return !AppStringComparer.Canonical.Equals(first.Key.Name, second.Key.Name)
                ? AppStringComparer.Canonical.Compare(first.Key.Name, second.Key.Name)
                : AppStringComparer.Canonical.Compare(first.Key.Id, second.Key.Id);
        });
        return [.. sorted.Take(count).Select(genre => genre.Key)];
    }

    /// <summary>The later of two times, either of which may be unknown.</summary>
    /// <param name="first">One.</param>
    /// <param name="second">The other.</param>
    /// <returns>The later one known, if either is.</returns>
    private static DateTimeOffset? Later(DateTimeOffset? first, DateTimeOffset? second) =>
        first is { } one && second is { } other ? (one > other ? one : other) : first ?? second;
}
