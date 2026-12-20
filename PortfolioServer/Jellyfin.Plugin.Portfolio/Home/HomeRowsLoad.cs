namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// One person's Home rows as one load makes them: its sources' rows (<see cref="HomeRowMaker"/>) placed in groups as
/// they come, in the order the sources go (<see cref="HomeRowSource.Sources"/>), after Continue Watching
/// (<see cref="HomeRowPlacement.Placing"/>), only as far as they're asked for, a few sources being asked ahead. Rows
/// are only ever added after those placed, so the pages it gives never change: a newer load takes its place instead
/// (<see cref="HomeRowsService"/>).
/// </summary>
internal sealed class HomeRowsLoad
{
    /// <summary>How many sources are asked at once ahead of the one being placed, mine: most give their rows at once,
    /// and those that ask Seerr take their time.</summary>
    internal const int SourcesAhead = 6;

    private readonly HomeRowMaker _maker;
    private readonly SemaphoreSlim _lock = new(1, 1);
    private readonly List<Task<(IReadOnlyList<HomeRow> Rows, bool IsComplete)>> _asked = [];
    private readonly TaskCompletionSource _firstPage = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private IReadOnlyList<HomeRowSource>? _sources;
    private HomeRowRanking? _ranking;
    private IReadOnlyList<HomeRow> _placed = [];
    private IReadOnlyList<HomeRowPlacement.CandidateRow> _candidates = [];
    private int _consumed;
    private bool _isDone;

    /// <summary>Initializes a new instance of the <see cref="HomeRowsLoad"/> class.</summary>
    /// <param name="maker">What makes its rows.</param>
    /// <param name="madeAt">When it was started.</param>
    /// <param name="version">Which of its person's changes it was started after (<see cref="HomeRowsService"/>).</param>
    internal HomeRowsLoad(HomeRowMaker maker, DateTimeOffset madeAt, long version)
    {
        _maker = maker;
        MadeAt = madeAt;
        Version = version;
    }

    /// <summary>Gets when it was started.</summary>
    internal DateTimeOffset MadeAt { get; }

    /// <summary>Gets which of its person's changes it was started after.</summary>
    internal long Version { get; }

    /// <summary>Gets a value indicating whether every row it has made so far is all its source would give.</summary>
    internal bool IsComplete => _maker.IsComplete;

    /// <summary>Gets a task that ends once its first page is placed, or it has failed: a load made ahead of being asked
    /// for takes the last one's place only then.</summary>
    internal Task FirstPage => _firstPage.Task;

    /// <summary>The rows from <paramref name="startIndex"/>, after Continue Watching, placing as many as that takes, and
    /// whether there may be more after them.</summary>
    /// <param name="startIndex">The first row's place, from 0.</param>
    /// <param name="limit">How many rows.</param>
    /// <param name="cancellationToken">Stops waiting; the rows go on being placed for the next ask.</param>
    /// <returns>The rows.</returns>
    internal async Task<HomeRowsPage> PageAsync(int startIndex, int limit, CancellationToken cancellationToken)
    {
        await PlaceAsync(startIndex + limit, cancellationToken).ConfigureAwait(false);
        await _lock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            var rows = _placed.Skip(1 + startIndex).Take(limit).ToList();
            return new HomeRowsPage(rows, !_isDone || _placed.Count - 1 > startIndex + limit);
        }
        finally
        {
            _lock.Release();
        }
    }

    /// <summary>Places rows until at least <paramref name="count"/> follow Continue Watching, or every source has given
    /// its rows.</summary>
    /// <param name="count">How many rows.</param>
    /// <param name="cancellationToken">Stops waiting.</param>
    /// <returns>A task that ends once they're placed.</returns>
    internal async Task PlaceAsync(int count, CancellationToken cancellationToken)
    {
        await _lock.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            await StartAsync(cancellationToken).ConfigureAwait(false);
            while (!_isDone && _placed.Count - 1 < count)
            {
                await PlaceNextAsync(cancellationToken).ConfigureAwait(false);
            }

            if (_placed.Count - 1 >= Math.Min(count, HomeRowsService.FirstPageCount) || _isDone)
            {
                _firstPage.TrySetResult();
            }
        }
        catch (Exception exception)
        {
            if (exception is not OperationCanceledException)
            {
                _firstPage.TrySetException(exception);
            }

            throw;
        }
        finally
        {
            _lock.Release();
        }
    }

    private async Task StartAsync(CancellationToken cancellationToken)
    {
        if (_sources is not null)
        {
            return;
        }

        var libraries = await _maker.LatestLibrariesAsync().WaitAsync(cancellationToken).ConfigureAwait(false);
        var continueWatching = _maker.ContinueWatchingAsync();
        var ranking = _maker.RankingAsync();
        _sources = HomeRowSource.Sources(libraries.Select(library => library.Id.ToString("N")));
        _ranking = await ranking.WaitAsync(cancellationToken).ConfigureAwait(false);
        _placed = [await continueWatching.WaitAsync(cancellationToken).ConfigureAwait(false)];
    }

    private async Task PlaceNextAsync(CancellationToken cancellationToken)
    {
        var sources = _sources!;
        for (var index = _asked.Count; index < Math.Min(sources.Count, _consumed + 1 + SourcesAhead); index++)
        {
            _asked.Add(_maker.RowsAsync(sources[index]));
        }

        if (_consumed == sources.Count)
        {
            (_placed, _candidates) = HomeRowPlacement.Placing([], _placed, _candidates, _ranking!, endsGroup: true);
            _isDone = true;
            return;
        }

        var source = sources[_consumed];
        var (rows, _) = await _asked[_consumed].WaitAsync(cancellationToken).ConfigureAwait(false);
        _consumed += 1;
        var endsGroup = _consumed == sources.Count;
        (_placed, _candidates) = HomeRowPlacement.Placing(rows, _placed, _candidates, _ranking!, source.FewestToShow, endsGroup);
        _isDone = endsGroup;
    }
}

/// <summary>Part of someone's Home rows, and whether there may be more after them.</summary>
/// <param name="Rows">The rows.</param>
/// <param name="HasMore">Whether there may be more.</param>
internal sealed record HomeRowsPage(IReadOnlyList<HomeRow> Rows, bool HasMore);
