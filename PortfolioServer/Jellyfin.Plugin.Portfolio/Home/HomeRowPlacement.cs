using System.Diagnostics.CodeAnalysis;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Where each of Home's rows after Continue Watching goes: ranked in groups by how well they suit the profile
/// (<see cref="HomeRowRanking"/>), special sections kept apart, and no row sharing titles with the two before it. It
/// follows the app's word for word (the "Placing rows" part of <c>HomeViewModel</c>, in PortfolioSharedUI's
/// <c>Home/HomeViewModel+RowSources.swift</c>), so the two are changed together.
/// </summary>
internal static class HomeRowPlacement
{
    /// <summary>How many other rows come between two special sections, at least (the owner's ask: "Can we try 4 rows
    /// of separation between special sections?", after "No special sections should be within two rows of each
    /// other").</summary>
    internal const int SpecialSectionSpacing = 4;

    /// <summary>How many rows before a row it shares no titles with (the owner's ask).</summary>
    internal const int CollisionReach = 2;

    /// <summary>The place on Home a Top 10 takes at the latest, Continue Watching counting as the first where it shows (the owner's
    /// ask: "a top 10s normally is within the top 5-7 sections and at most in the top 15"), where its source loaded
    /// with the rows placed before it. With both Top 10s still to place, the first goes
    /// <see cref="SpecialSectionSpacing"/> and one more rows sooner, so the second can still keep its distance.</summary>
    internal const int TopTenLatestPlace = 15;

    /// <summary>How many rows Home ranks together, a group at a time: the owner's ("groups of 20 home rows").</summary>
    internal const int RankingGroupSize = 20;

    /// <summary>How few rows ranked but not showing yet are left before Home gathers the next group, so it's ranked
    /// before focus gets there (mine, and the owner's to change).</summary>
    internal const int GroupLead = 10;

    /// <summary>
    /// Home's rows once <paramref name="rows"/>, as their sources loaded them, join the <paramref name="candidates"/>
    /// for the places after those <paramref name="placed"/> already. Rows are ranked in groups (the owner's ask: "All
    /// these should be fetched and re-ranked in groups of 20 home rows"): once <see cref="RankingGroupSize"/> rows have
    /// gathered that haven't been ranked, or the group ends sooner (<paramref name="endsGroup"/>, as every source has
    /// loaded), the whole group goes after those placed, in order. Each place goes to the row of the group that suits
    /// the profile best (<see cref="HomeRowRanking"/>), ties going to the first to have loaded, but never to
    /// <list type="bullet">
    /// <item><description>a special section (<see cref="HomeRow.IsSpecialSection"/>: a Top 10 or a collection's row)
    /// while fewer than <see cref="SpecialSectionSpacing"/> other rows have come since the special section placed
    /// last, so four rows come between any two (the owner's ask: "Can we try 4 rows of separation between special
    /// sections?");</description></item>
    /// <item><description>a row with a title one of the <see cref="CollisionReach"/> rows before it has, an episode
    /// counting as its show, so the same title doesn't show in rows near each other (the owner's asks: "if movie A
    /// appears in row 4 then we should avoid placing rows that display it in spot number 2,3,5, and 6", and "for rows
    /// that repeat titles we should apply that to all rows"), Continue Watching and the Top 10s
    /// included,</description></item>
    /// <item><description>a collection's row where it would keep a Top 10 still to place from its place by
    /// <see cref="TopTenLatestPlace"/>,</description></item>
    /// </list>
    /// the group's first row reading the rows before it, so both hold across groups. A Top 10 that reaches its latest
    /// place goes there, whatever it scores and whatever it shares with the rows before it
    /// (<see cref="TopTenLatestPlace"/>), or as soon after as it can keep its distance, where it loaded too late. Where every row that may go next
    /// shares titles with those before it, the best of them that still has as many as it shows with
    /// (<paramref name="fewestToShow"/>, from its source) once those titles are left out goes, without them (the
    /// owner's ask: "removing the duplicated movies if we have no choice but to have rows that share movies next to
    /// each other"). A row that can't be cut down so, as a Top 10 or a collection's row can't, goes once nothing else
    /// can, at the end of its group (the owner's ask: "Put it at the very end"), repeats and all: those sharing fewest
    /// titles with the rows before them first. A special section that can't keep its distance waits for the next
    /// group, and with no more to come, doesn't show.
    /// <para>Rows are only ever added after those placed, so nothing above them moves. Placed is still data alone:
    /// the browsing view is handed rows only as focus comes near (the owner's ask: "We should still lazily load the
    /// UI").</para>
    /// </summary>
    /// <param name="rows">The rows a source just loaded, in its order.</param>
    /// <param name="placed">The rows placed already, Continue Watching first.</param>
    /// <param name="candidates">The rows loaded that haven't been placed yet.</param>
    /// <param name="ranking">How well each row suits the profile.</param>
    /// <param name="fewestToShow">How few titles <paramref name="rows"/> can be cut down to
    /// (<see cref="HomeRowSource.FewestToShow"/>); none if they can't be.</param>
    /// <param name="endsGroup">Whether the group gathering ends with them, whether or not it's full.</param>
    /// <returns>The rows placed, and those still to place: all of them carried over to the next group once a group
    /// has been placed.</returns>
    internal static (IReadOnlyList<HomeRow> Placed, IReadOnlyList<CandidateRow> Candidates) Placing(
        IReadOnlyList<HomeRow> rows,
        IReadOnlyList<HomeRow> placed,
        IReadOnlyList<CandidateRow> candidates,
        HomeRowRanking ranking,
        int? fewestToShow = null,
        bool endsGroup = false)
    {
        var group = candidates.Concat(rows.Select(row => new CandidateRow(row, ranking.Score(row), fewestToShow))).ToList();
        if (!endsGroup && group.Count(candidate => !candidate.IsCarriedOver) < RankingGroupSize)
        {
            return (placed, group);
        }

        var ordered = new List<HomeRow>(placed);
        while (NextToPlace(ordered, group, ranking) is { } next)
        {
            group.RemoveAt(next.Index);
            ordered.Add(next.Row);
        }

        return (ordered, group.Select(candidate => candidate with { IsCarriedOver = true }).ToList());
    }

    /// <summary>Which of <paramref name="candidates"/> takes the place after <paramref name="placed"/>, if one can, and
    /// the row it places: of those that may (a special section only once far enough from the last), the best scored
    /// sharing no title with the <see cref="CollisionReach"/> rows before it, the first to have loaded of those scored
    /// as well; else the best scored of those still showing as many as they can with once the titles they share are
    /// left out, without them (<see cref="WithoutTitles"/>), scored as they'd show; else the one sharing fewest, the
    /// best scored of those sharing as few, as it is. None while only special sections too close to the last are
    /// left.</summary>
    /// <param name="placed">The rows placed already.</param>
    /// <param name="candidates">The rows that may go next.</param>
    /// <param name="ranking">How well each row suits the profile.</param>
    /// <returns>Which candidate goes next, by its place among them, and the row it places; none if none can.</returns>
    internal static (int Index, HomeRow Row)? NextToPlace(
        IReadOnlyList<HomeRow> placed,
        IReadOnlyList<CandidateRow> candidates,
        HomeRowRanking ranking)
    {
        var isSpaced = RowsSinceSpecialSection(placed) >= SpecialSectionSpacing;
        // The place being filled, Continue Watching the first where it shows: placing starts with it, even empty.
        var place = placed.Count(row => row.Titles.Count > 0) + 1;
        var topTens = Enumerable.Range(0, candidates.Count).Where(index => candidates[index].Row.IsTopTen).ToList();
        var latestPlace = LatestPlaceForTopTen(topTens.Count);
        if (isSpaced && place >= latestPlace && First(topTens, (a, b) => candidates[a].Score > candidates[b].Score, out var due))
        {
            return (due, candidates[due].Row);
        }

        var ready = Enumerable.Range(0, candidates.Count)
            .Where(index => isSpaced || !candidates[index].Row.IsSpecialSection)
            // A collection's row waits where the next special section it allows would come after the Top 10's place.
            .Where(index => !candidates[index].Row.IsSpecialSection || candidates[index].Row.IsTopTen || place + SpecialSectionSpacing < latestPlace)
            .ToList();
        var nearby = placed.TakeLast(CollisionReach).Select(Titles).ToList();
        var shared = ready.ToDictionary(index => index, index =>
        {
            var titles = Titles(candidates[index].Row);
            return nearby.Sum(near => near.Count(titles.Contains));
        });
        // As the app's `min(by:)`, `First` keeps the first of those that compare equal, the first to have loaded.
        if (First(ready.Where(index => shared[index] == 0), (a, b) => candidates[a].Score > candidates[b].Score, out var clear))
        {
            return (clear, candidates[clear].Row);
        }

        var nearbyTitles = new HashSet<string>(StringComparer.Ordinal);
        foreach (var near in nearby)
        {
            nearbyTitles.UnionWith(near);
        }

        var cutDown = new List<(int Index, HomeRow Row, double Score)>();
        foreach (var index in ready)
        {
            if (WithoutTitles(nearbyTitles, candidates[index]) is { } row)
            {
                cutDown.Add((index, row, ranking.Score(row)));
            }
        }

        if (First(cutDown, (a, b) => a.Score > b.Score, out var best))
        {
            return (best.Index, best.Row);
        }

        if (First(
            ready,
            (a, b) => shared[a] < shared[b] || (shared[a] == shared[b] && -candidates[a].Score < -candidates[b].Score),
            out var fewest))
        {
            return (fewest, candidates[fewest].Row);
        }

        return null;
    }

    /// <summary>The place the next Top 10 takes at the latest, with <paramref name="topTens"/> of them still to place:
    /// <see cref="TopTenLatestPlace"/> for the last, and <see cref="SpecialSectionSpacing"/> and one more sooner for
    /// each still to come after it; as good as none with none.</summary>
    /// <param name="topTens">How many Top 10s are still to place.</param>
    /// <returns>The place, Continue Watching the first.</returns>
    internal static int LatestPlaceForTopTen(int topTens) =>
        topTens == 0 ? int.MaxValue : TopTenLatestPlace - ((topTens - 1) * (SpecialSectionSpacing + 1));

    /// <summary><paramref name="candidate"/>'s row without the titles among <paramref name="titles"/>, if it can be cut
    /// down so and still has as many as it shows with (<see cref="CandidateRow.FewestToShow"/>): never a special
    /// section's, whose titles are what it is.</summary>
    /// <param name="titles">The titles to leave out, by <see cref="HomeTitle.TitleKey"/>.</param>
    /// <param name="candidate">The row that may go next.</param>
    /// <returns>Its row without them; none if it can't be cut down so.</returns>
    internal static HomeRow? WithoutTitles(IReadOnlySet<string> titles, CandidateRow candidate)
    {
        if (candidate.FewestToShow is not { } fewest || candidate.Row.IsSpecialSection)
        {
            return null;
        }

        var row = candidate.Row;
        var kept = row.Titles.Where(title => !titles.Contains(title.TitleKey)).ToList();
        return kept.Count >= fewest ? row with { Titles = kept } : null;
    }

    /// <summary>The titles <paramref name="row"/> shows, an episode as its show (<see cref="HomeTitle.TitleKey"/>, the
    /// app's <c>title(of:)</c>).</summary>
    /// <param name="row">The row.</param>
    /// <returns>Its titles.</returns>
    internal static HashSet<string> Titles(HomeRow row) => row.Titles.Select(title => title.TitleKey).ToHashSet(StringComparer.Ordinal);

    /// <summary>How many of <paramref name="rows"/> come after the last special section among them; as good as any
    /// number with none.</summary>
    /// <param name="rows">The rows, in order.</param>
    /// <returns>How many.</returns>
    internal static int RowsSinceSpecialSection(IReadOnlyList<HomeRow> rows)
    {
        for (var index = rows.Count - 1; index >= 0; index--)
        {
            if (rows[index].IsSpecialSection)
            {
                return rows.Count - 1 - index;
            }
        }

        return int.MaxValue;
    }

    /// <summary>Those of <paramref name="rows"/> that aren't among <paramref name="shown"/> already, by identifier, each
    /// once: a row kept from an earlier load, such as one of the server's recommendations or a genre's, can be one a
    /// newer source has given since, and the app tells rows apart by identifier (the app's
    /// <c>rows(_:besides:)</c>).</summary>
    /// <param name="rows">The rows a source just loaded.</param>
    /// <param name="shown">The rows placed or still to place.</param>
    /// <returns>Those that aren't among them.</returns>
    internal static IReadOnlyList<HomeRow> RowsBesides(IReadOnlyList<HomeRow> rows, IEnumerable<HomeRow> shown)
    {
        var ids = shown.Select(row => row.Id).ToHashSet(StringComparer.Ordinal);
        return rows.Where(row => ids.Add(row.Id)).ToList();
    }

    /// <summary>The first of <paramref name="items"/> none of the rest comes before, as Swift's <c>min(by:)</c> finds
    /// it: a later one takes its place only if it comes strictly before it.</summary>
    private static bool First<T>(IEnumerable<T> items, Func<T, T, bool> comesBefore, [MaybeNullWhen(false)] out T first)
    {
        using var enumerator = items.GetEnumerator();
        if (!enumerator.MoveNext())
        {
            first = default;
            return false;
        }

        var result = enumerator.Current;
        while (enumerator.MoveNext())
        {
            if (comesBefore(enumerator.Current, result))
            {
                result = enumerator.Current;
            }
        }

        first = result;
        return true;
    }

    /// <summary>A row loaded that hasn't been ranked into Home yet, with how well it suits the profile
    /// (<see cref="HomeRowRanking.Score"/>): one Home may place next. The app's <c>HomeViewModel.CandidateRow</c>.</summary>
    /// <param name="Row">The row.</param>
    /// <param name="Score">How well it suits the profile.</param>
    /// <param name="FewestToShow">How few titles it can be cut down to (<see cref="HomeRowSource.FewestToShow"/>); none
    /// if it can't be.</param>
    /// <param name="IsCarriedOver">Whether it's a special section carried over from a group it couldn't keep its
    /// distance in: it doesn't count toward the next group's rows.</param>
    internal sealed record CandidateRow(HomeRow Row, double Score, int? FewestToShow = null, bool IsCarriedOver = false);
}
