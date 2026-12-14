namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>Whether a trailer may be looked up on YouTube now.</summary>
public enum YouTubeAnswer
{
    /// <summary>It may.</summary>
    Open,

    /// <summary>YouTube turned the server away lately, so nothing is asked of it for a while.</summary>
    Blocked,

    /// <summary>As many trailers have been looked up on request in the last hour as may be.</summary>
    Busy,
}

/// <summary>
/// What the plugin knows of how YouTube takes to the server, shared by the nightly downloads and the trailers
/// streamed on request, which both reach YouTube from the server's address: whether it's turning the server
/// away, and how many trailers have been looked up on request in the last hour.
/// </summary>
public class YouTubeGate
{
    /// <summary>
    /// How many trailers may be looked up on request in any hour, mine: a third of the roughly 300 videos an
    /// hour yt-dlp's wiki gives as YouTube's limit for a session that isn't signed in, leaving the rest for the
    /// nightly downloads, which pace themselves.
    /// </summary>
    internal const int OnRequestHourlyLimit = 100;

    /// <summary>How long nothing is asked of YouTube once it turns the server away, mine.</summary>
    internal static readonly TimeSpan BlockedFor = TimeSpan.FromHours(1);

    private static readonly TimeSpan _hour = TimeSpan.FromHours(1);

    private readonly TimeProvider _timeProvider;
    private readonly Lock _lock = new();
    private readonly Queue<DateTimeOffset> _onRequest = new();
    private DateTimeOffset _blockedUntil = DateTimeOffset.MinValue;

    /// <summary>Initializes a new instance of the <see cref="YouTubeGate"/> class.</summary>
    /// <param name="timeProvider">The time.</param>
    public YouTubeGate(TimeProvider timeProvider) => _timeProvider = timeProvider;

    /// <summary>Gets a value indicating whether YouTube turned the server away lately.</summary>
    public bool IsBlocked
    {
        get
        {
            lock (_lock)
            {
                return _blockedUntil > _timeProvider.GetUtcNow();
            }
        }
    }

    /// <summary>Notes that YouTube turned the server away, so nothing is asked of it for <see cref="BlockedFor"/>.</summary>
    public void Blocked()
    {
        lock (_lock)
        {
            _blockedUntil = _timeProvider.GetUtcNow() + BlockedFor;
        }
    }

    /// <summary>Whether a trailer may be looked up on request now, counting it if it may.</summary>
    /// <returns>Whether it may, else why not.</returns>
    public YouTubeAnswer LookUpOnRequest()
    {
        lock (_lock)
        {
            var now = _timeProvider.GetUtcNow();
            if (_blockedUntil > now)
            {
                return YouTubeAnswer.Blocked;
            }

            while (_onRequest.TryPeek(out var oldest) && now - oldest >= _hour)
            {
                _onRequest.Dequeue();
            }

            if (_onRequest.Count >= OnRequestHourlyLimit)
            {
                return YouTubeAnswer.Busy;
            }

            _onRequest.Enqueue(now);
            return YouTubeAnswer.Open;
        }
    }
}
