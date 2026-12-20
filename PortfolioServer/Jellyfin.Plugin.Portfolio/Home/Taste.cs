using System.Collections.ObjectModel;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>What someone's part in a movie is, as far as <see cref="Taste"/> reads it.</summary>
internal enum TasteCreditKind
{
    /// <summary>They act in it: in the cast, not a guest star.</summary>
    Actor,

    /// <summary>They directed it.</summary>
    Director,

    /// <summary>Anything else, a guest star's part included, which <see cref="Taste"/> doesn't weigh, though it
    /// names the people it leads with by their credits of any part.</summary>
    Other,
}

/// <summary>Someone credited on a movie, as the app's <c>Credit</c> has them.</summary>
/// <param name="PersonId">The person's identifier on the server.</param>
/// <param name="Name">Their name.</param>
/// <param name="Kind">Their part in it.</param>
internal sealed record TasteCredit(string PersonId, string Name, TasteCreditKind Kind);

/// <summary>One of a movie's audio tracks, as the app's <c>MediaVersion.Audio</c> has it.</summary>
/// <param name="Language">Its language, as the server writes its code ("eng"), if it says.</param>
/// <param name="IsDefault">Whether it's the file's default track.</param>
internal sealed record TasteAudio(string? Language, bool IsDefault = false);

/// <summary>
/// A movie, with its details, as <see cref="Taste"/> reads it: what the app's <c>Taste</c> reads of a
/// <c>MediaItem</c> (its user data included) and its <c>MediaItemDetails</c>, together.
/// </summary>
internal sealed record TasteMovie
{
    /// <summary>Gets its identifier on the server.</summary>
    public required string Id { get; init; }

    /// <summary>Gets its title.</summary>
    public required string Name { get; init; }

    /// <summary>Gets its community rating, out of 10, if it has one.</summary>
    public double? CommunityRating { get; init; }

    /// <summary>Gets its genres, by name.</summary>
    public IReadOnlyList<string> Genres { get; init; } = [];

    /// <summary>Gets a value indicating whether the profile has watched it.</summary>
    public bool IsPlayed { get; init; }

    /// <summary>Gets how many times the profile has played it.</summary>
    public int PlayCount { get; init; }

    /// <summary>Gets when the profile last started playing it, if they have.</summary>
    public DateTimeOffset? LastPlayed { get; init; }

    /// <summary>Gets where the profile left off playing it: zero when there's nothing to resume.</summary>
    public TimeSpan PlaybackPosition { get; init; }

    /// <summary>Gets a value indicating whether there's somewhere to resume it from.</summary>
    public bool CanResume => PlaybackPosition > TimeSpan.Zero;

    /// <summary>Gets who's credited on it: the cast, then the crew, in the server's order.</summary>
    public IReadOnlyList<TasteCredit> Credits { get; init; } = [];

    /// <summary>Gets its studios, by name.</summary>
    public IReadOnlyList<string> Studios { get; init; } = [];

    /// <summary>Gets the audio tracks of its first version, the one Play plays, as the app reads them from its
    /// details' version, else its item's: none if the server doesn't know its file.</summary>
    public IReadOnlyList<TasteAudio> Audio { get; init; } = [];
}

/// <summary>
/// What a profile tends to watch, from the movies they've watched: how much each genre, director, actor, studio and
/// audio language counts with them, recent and rewatched movies counting more. Tailored for You scores the movies
/// they haven't watched by how much they share with it (<see cref="Best"/>).
/// </summary>
/// <remarks>
/// <para>
/// This follows the app's <c>Taste</c> (in PortfolioShared's Recommendations) word for word, and its tests are the
/// app's <c>TasteTests</c>: change one and change the other. Its numbers are the app's.
/// </para>
/// <list type="bullet">
/// <item><description>Each watched movie counts half as much for each <see cref="HalfLife"/> it was played before
/// the most recent play, and once more for each doubling of how many times it's been played: twice as much played
/// twice, three times as much played four times. A movie with no date it was played counts as if played when the
/// oldest that has one was.</description></item>
/// <item><description>A trait's affinity is how much the watched movies with it count, as a share of the trait of
/// its kind that counts most, which is 1. Shares within a kind, rather than of every movie, keep people, who are each
/// in few movies, from counting for little beside genres, which many movies share.</description></item>
/// <item><description>A movie's score adds up, for each kind, its strongest affinities, as many as that kind counts
/// (<see cref="CountedOf"/>), times how much that kind weighs (<see cref="WeightOf"/>).</description></item>
/// </list>
/// <para>
/// Names and identifiers match and are ordered as the app's Swift strings are (<see cref="AppStringComparer"/>).
/// </para>
/// </remarks>
internal sealed class Taste
{
    /// <summary>How long before the most recent play a movie was played to count half as much: 90 days, the
    /// app's.</summary>
    internal static readonly TimeSpan HalfLife = TimeSpan.FromDays(90);

    /// <summary>Every kind, in the order the app's <c>Kind.allCases</c> has them, which is the order a score adds
    /// them up in.</summary>
    private static readonly Kind[] Kinds = [Kind.Genre, Kind.Director, Kind.Actor, Kind.Studio, Kind.Language];

    /// <summary>The kinds of people, directors first, as the app goes through them.</summary>
    private static readonly Kind[] PeopleKinds = [Kind.Director, Kind.Actor];

    /// <summary>Each kind's traits, by name or a person's identifier, and their affinity: 1 for the one that counts
    /// most. A kind none of the watched movies has a trait of isn't here.</summary>
    private readonly Dictionary<Kind, IReadOnlyDictionary<string, double>> _affinities;

    /// <summary>The movies it's made from, which are never among the best for it.</summary>
    private readonly HashSet<string> _watched;

    /// <summary>The names of the people credited on them, by their identifiers: the first credit's name for
    /// each.</summary>
    private readonly Dictionary<string, string> _names;

    /// <summary>Initializes a new instance of the <see cref="Taste"/> class: what <paramref name="watched"/> says of
    /// the profile.</summary>
    /// <param name="watched">The movies they've watched, each with its details.</param>
    internal Taste(IEnumerable<TasteMovie> watched)
    {
        var movies = watched.ToList();
        var newest = movies.Max(movie => movie.LastPlayed);
        var oldest = movies.Min(movie => movie.LastPlayed);
        var totals = new Dictionary<Kind, Dictionary<string, double>>();
        foreach (var movie in movies)
        {
            var weight = Weight(movie, newest, oldest);
            foreach (var kind in Kinds)
            {
                foreach (var trait in Traits(kind, movie))
                {
                    if (!totals.TryGetValue(kind, out var traits))
                    {
                        traits = new Dictionary<string, double>(AppStringComparer.Canonical);
                        totals[kind] = traits;
                    }

                    traits[trait] = traits.GetValueOrDefault(trait) + weight;
                }
            }
        }

        _affinities = totals.ToDictionary(kind => kind.Key, kind => Shares(kind.Value));
        _watched = movies.Select(movie => movie.Id).ToHashSet(AppStringComparer.Canonical);
        _names = new Dictionary<string, string>(AppStringComparer.Canonical);
        foreach (var credit in movies.SelectMany(movie => movie.Credits))
        {
            _names.TryAdd(credit.PersonId, credit.Name);
        }
    }

    /// <summary>The kinds of trait a movie has, how many of each count toward its score (<see cref="CountedOf"/>),
    /// and how much (<see cref="WeightOf"/>).</summary>
    internal enum Kind
    {
        /// <summary>Its genres.</summary>
        Genre,

        /// <summary>Its directors.</summary>
        Director,

        /// <summary>Its actors.</summary>
        Actor,

        /// <summary>Its studios.</summary>
        Studio,

        /// <summary>The language of its default audio track, else of its first.</summary>
        Language,
    }

    /// <summary>Gets a value indicating whether it knows nothing of the profile: they haven't watched anything with
    /// a trait it weighs.</summary>
    internal bool IsEmpty => _affinities.Values.All(traits => traits.Count == 0);

    /// <summary>Gets how much each genre the profile watches movies in counts with them, by name: 1 for the one
    /// that counts most. Home ranks its rows by it.</summary>
    internal IReadOnlyDictionary<string, double> GenreAffinities =>
        _affinities.GetValueOrDefault(Kind.Genre) ?? ReadOnlyDictionary<string, double>.Empty;

    /// <summary>How many of a movie's traits of <paramref name="kind"/> count toward its score, its strongest: 2
    /// genres and actors, 1 director, studio and language, the app's.</summary>
    /// <param name="kind">The kind.</param>
    /// <returns>How many count.</returns>
    internal static int CountedOf(Kind kind) => kind switch
    {
        Kind.Genre or Kind.Actor => 2,
        Kind.Director or Kind.Studio or Kind.Language => 1,
        _ => throw new ArgumentOutOfRangeException(nameof(kind), kind, null),
    };

    /// <summary>How much each of a movie's traits of <paramref name="kind"/> that counts weighs: 1 for a genre and
    /// a director, 0.75 for an actor, 0.5 for a studio and a language, the app's.</summary>
    /// <param name="kind">The kind.</param>
    /// <returns>How much it weighs.</returns>
    internal static double WeightOf(Kind kind) => kind switch
    {
        Kind.Genre or Kind.Director => 1,
        Kind.Actor => 0.75,
        Kind.Studio or Kind.Language => 0.5,
        _ => throw new ArgumentOutOfRangeException(nameof(kind), kind, null),
    };

    /// <summary>How much a watched movie counts: by how long before <paramref name="newestPlay"/> it was played,
    /// and how many times.</summary>
    /// <param name="movie">The movie.</param>
    /// <param name="newestPlay">When the most recent of the watched movies was played, if any was dated.</param>
    /// <param name="oldestPlay">When the oldest of them was played, if any was dated.</param>
    /// <returns>How much it counts.</returns>
    internal static double Weight(TasteMovie movie, DateTimeOffset? newestPlay, DateTimeOffset? oldestPlay)
    {
        var recency = 1.0;
        if (newestPlay is { } newest && (movie.LastPlayed ?? oldestPlay) is { } played)
        {
            recency = Math.Pow(0.5, Math.Max(0, (newest - played).TotalSeconds) / HalfLife.TotalSeconds);
        }

        var rewatching = 1 + Math.Log2(Math.Max(1, movie.PlayCount));
        return recency * rewatching;
    }

    /// <summary>A movie's traits of <paramref name="kind"/>: genres and studios by name, people by their
    /// identifiers, and its audio language as its server names it, without case.</summary>
    /// <param name="kind">The kind.</param>
    /// <param name="movie">The movie.</param>
    /// <returns>Its traits of that kind, each once.</returns>
    internal static IReadOnlySet<string> Traits(Kind kind, TasteMovie movie)
    {
        switch (kind)
        {
            case Kind.Genre:
                return movie.Genres.ToHashSet(AppStringComparer.Canonical);
            case Kind.Director:
                return People(movie, TasteCreditKind.Director);
            case Kind.Actor:
                return People(movie, TasteCreditKind.Actor);
            case Kind.Studio:
                return movie.Studios.ToHashSet(AppStringComparer.Canonical);
            case Kind.Language:
                var audio = movie.Audio;
                var language = (audio.FirstOrDefault(track => track.IsDefault) ?? audio.FirstOrDefault())?.Language?.ToLowerInvariant();
                return string.IsNullOrEmpty(language) || language == "und"
                    ? new HashSet<string>(AppStringComparer.Canonical)
                    : new HashSet<string>([language], AppStringComparer.Canonical);
            default:
                throw new ArgumentOutOfRangeException(nameof(kind), kind, null);
        }
    }

    /// <summary>How much <paramref name="movie"/> shares with what the profile watches: 0 if nothing.</summary>
    /// <param name="movie">The movie, with its details.</param>
    /// <returns>Its score.</returns>
    internal double Score(TasteMovie movie)
    {
        var score = 0.0;
        foreach (var kind in Kinds)
        {
            score += Match(kind, movie) * WeightOf(kind);
        }

        return score;
    }

    /// <summary>The movies among <paramref name="candidates"/> that suit the profile best, best first, up to
    /// <paramref name="limit"/>, each once.</summary>
    /// <remarks>Only movies they haven't watched or started, which share a genre, someone or a studio with what
    /// they've watched: a language alone doesn't make a movie suit them, though it tips the balance between movies
    /// that share more. Those that score the same go by their community rating, then by name
    /// (<see cref="AppStringComparer.StandardCompare"/>), then by identifier.</remarks>
    /// <param name="candidates">The movies to choose from, each with its details.</param>
    /// <param name="limit">The most to choose.</param>
    /// <returns>The movies chosen, best first.</returns>
    internal IReadOnlyList<TasteMovie> Best(IEnumerable<TasteMovie> candidates, int limit)
    {
        var seen = new HashSet<string>(AppStringComparer.Canonical);
        var scored = new List<(TasteMovie Movie, double Score)>();
        foreach (var movie in candidates)
        {
            if (!seen.Add(movie.Id) || _watched.Contains(movie.Id) || movie.IsPlayed || movie.CanResume
                || !Kinds.Any(kind => kind != Kind.Language && Match(kind, movie) > 0))
            {
                continue;
            }

            scored.Add((movie, Score(movie)));
        }

        scored.Sort((first, second) =>
        {
            if (first.Score != second.Score)
            {
                return first.Score > second.Score ? -1 : 1;
            }

            var firstRating = first.Movie.CommunityRating ?? 0;
            var secondRating = second.Movie.CommunityRating ?? 0;
            if (firstRating != secondRating)
            {
                return firstRating > secondRating ? -1 : 1;
            }

            var byName = AppStringComparer.StandardCompare(first.Movie.Name, second.Movie.Name);
            return byName != 0 ? byName : AppStringComparer.Canonical.Compare(first.Movie.Id, second.Movie.Id);
        });
        return [.. scored.Take(limit).Select(candidate => candidate.Movie)];
    }

    /// <summary>The people who count most with the profile, directors and actors together, by their identifiers,
    /// most first: up to <paramref name="count"/>. Movies with them are where those that suit the profile are
    /// likeliest.</summary>
    /// <param name="count">The most to give.</param>
    /// <returns>Their identifiers.</returns>
    internal IReadOnlyList<string> LeadingPeople(int count)
    {
        var people = new Dictionary<string, double>(AppStringComparer.Canonical);
        foreach (var kind in PeopleKinds)
        {
            foreach (var (person, affinity) in _affinities.GetValueOrDefault(kind) ?? ReadOnlyDictionary<string, double>.Empty)
            {
                people[person] = Math.Max(people.GetValueOrDefault(person), affinity * WeightOf(kind));
            }
        }

        return Leading(people, count);
    }

    /// <summary>The people who count most with the profile, as <see cref="LeadingPeople"/> finds them, each with
    /// their name and what they count most for, directing (<see cref="TasteCreditKind.Director"/>) or acting
    /// (<see cref="TasteCreditKind.Actor"/>): up to <paramref name="count"/>. Home has a row of the movies of
    /// each.</summary>
    /// <param name="count">The most to give.</param>
    /// <returns>Their credits.</returns>
    internal IReadOnlyList<TasteCredit> LeadingCredits(int count)
    {
        var people = new Dictionary<string, (double Affinity, TasteCreditKind Kind)>(AppStringComparer.Canonical);
        foreach (var kind in PeopleKinds)
        {
            foreach (var (person, affinity) in _affinities.GetValueOrDefault(kind) ?? ReadOnlyDictionary<string, double>.Empty)
            {
                var weighed = affinity * WeightOf(kind);
                if (weighed > (people.TryGetValue(person, out var known) ? known.Affinity : 0))
                {
                    people[person] = (weighed, kind == Kind.Director ? TasteCreditKind.Director : TasteCreditKind.Actor);
                }
            }
        }

        var affinities = people.ToDictionary(person => person.Key, person => person.Value.Affinity, AppStringComparer.Canonical);
        var credits = new List<TasteCredit>();
        foreach (var id in Leading(affinities, count))
        {
            if (_names.TryGetValue(id, out var name) && people.TryGetValue(id, out var person))
            {
                credits.Add(new TasteCredit(id, name, person.Kind));
            }
        }

        return credits;
    }

    /// <summary>The genres that count most with the profile, by name, most first: up to
    /// <paramref name="count"/>.</summary>
    /// <param name="count">The most to give.</param>
    /// <returns>Their names.</returns>
    internal IReadOnlyList<string> LeadingGenres(int count) => Leading(GenreAffinities, count);

    /// <summary>Each trait's total as a share of the one that counts most, which is 1: none if none counts.</summary>
    /// <param name="totals">How much each trait counts.</param>
    /// <returns>Their affinities.</returns>
    private static IReadOnlyDictionary<string, double> Shares(Dictionary<string, double> totals)
    {
        var most = totals.Count == 0 ? 0 : totals.Values.Max();
        if (!(most > 0))
        {
            return ReadOnlyDictionary<string, double>.Empty;
        }

        return totals.ToDictionary(trait => trait.Key, trait => trait.Value / most, AppStringComparer.Canonical).AsReadOnly();
    }

    /// <summary>A movie's people of a part, by their identifiers.</summary>
    /// <param name="movie">The movie.</param>
    /// <param name="kind">The part.</param>
    /// <returns>Their identifiers, each once.</returns>
    private static HashSet<string> People(TasteMovie movie, TasteCreditKind kind) =>
        movie.Credits.Where(credit => credit.Kind == kind).Select(credit => credit.PersonId).ToHashSet(AppStringComparer.Canonical);

    /// <summary>The <paramref name="count"/> traits with the highest affinity, highest first, then in order of
    /// name.</summary>
    /// <param name="traits">The traits and their affinities.</param>
    /// <param name="count">The most to give.</param>
    /// <returns>The traits.</returns>
    private static List<string> Leading(IReadOnlyDictionary<string, double> traits, int count)
    {
        var sorted = traits.ToList();
        sorted.Sort((first, second) => first.Value != second.Value
            ? (first.Value > second.Value ? -1 : 1)
            : AppStringComparer.Canonical.Compare(first.Key, second.Key));
        return [.. sorted.Take(count).Select(trait => trait.Key)];
    }

    /// <summary>How much <paramref name="movie"/>'s traits of <paramref name="kind"/> share with what the profile
    /// watches: its strongest affinities, as many as the kind counts, added up.</summary>
    /// <param name="kind">The kind.</param>
    /// <param name="movie">The movie.</param>
    /// <returns>How much they share.</returns>
    private double Match(Kind kind, TasteMovie movie)
    {
        if (!_affinities.TryGetValue(kind, out var affinities))
        {
            return 0;
        }

        var matched = new List<double>();
        foreach (var trait in Traits(kind, movie))
        {
            if (affinities.TryGetValue(trait, out var affinity))
            {
                matched.Add(affinity);
            }
        }

        matched.Sort((first, second) => second.CompareTo(first));
        var total = 0.0;
        foreach (var affinity in matched.Take(CountedOf(kind)))
        {
            total += affinity;
        }

        return total;
    }
}
