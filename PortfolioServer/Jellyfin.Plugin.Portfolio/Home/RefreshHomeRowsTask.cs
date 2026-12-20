using MediaBrowser.Model.Tasks;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Makes everyone's Home rows again once a day (the owner's ask: "We need to update these rows once a day or when their
/// Jellyfin content changes"), for those who asked for them in the last week: the Top 10s change daily, and so does
/// what Seerr suggests.
/// </summary>
public class RefreshHomeRowsTask : IScheduledTask
{
    private readonly HomeRowsService _rows;

    /// <summary>Initializes a new instance of the <see cref="RefreshHomeRowsTask"/> class.</summary>
    /// <param name="rows">Home's rows.</param>
    public RefreshHomeRowsTask(HomeRowsService rows)
    {
        _rows = rows;
    }

    /// <inheritdoc/>
    public string Name => "Refresh Home Rows";

    /// <inheritdoc/>
    public string Key => "PortfolioRefreshHomeRows";

    /// <inheritdoc/>
    public string Description => "Makes the Home rows Portfolio's apps show again, for everyone who asked for them in the last week.";

    /// <inheritdoc/>
    public string Category => "Portfolio";

    /// <inheritdoc/>
    public async Task ExecuteAsync(IProgress<double> progress, CancellationToken cancellationToken)
    {
        await _rows.MakeAllAgainAsync(cancellationToken).ConfigureAwait(false);
        progress.Report(100);
    }

    /// <summary>Daily at 5:00, after the trailers' downloads, mine.</summary>
    /// <returns>Its trigger.</returns>
    public IEnumerable<TaskTriggerInfo> GetDefaultTriggers() =>
    [
        new TaskTriggerInfo { Type = TaskTriggerInfoType.DailyTrigger, TimeOfDayTicks = TimeSpan.FromHours(5).Ticks },
    ];
}
