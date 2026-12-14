using MediaBrowser.Controller.Library;
using MediaBrowser.Model.Tasks;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>
/// Queues Download Trailers after each library scan, so what's just been added gets its trailer that day
/// rather than the next night, while the plugin's settings have trailers on.
/// </summary>
public class DownloadTrailersAfterScan : ILibraryPostScanTask
{
    private readonly ITaskManager _taskManager;

    /// <summary>Initializes a new instance of the <see cref="DownloadTrailersAfterScan"/> class.</summary>
    /// <param name="taskManager">The server's scheduled tasks.</param>
    public DownloadTrailersAfterScan(ITaskManager taskManager)
    {
        _taskManager = taskManager;
    }

    /// <inheritdoc />
    public Task Run(IProgress<double> progress, CancellationToken cancellationToken)
    {
        if (Plugin.Instance?.Configuration.DownloadsTrailers == true)
        {
            _taskManager.QueueIfNotRunning<DownloadTrailersTask>();
        }

        progress.Report(100);
        return Task.CompletedTask;
    }
}
