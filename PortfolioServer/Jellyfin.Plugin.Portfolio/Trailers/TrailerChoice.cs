namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>Which of an item's trailers on the web to download.</summary>
internal static class TrailerChoice
{
    /// <summary>
    /// The trailer to download: one on YouTube, preferring an official trailer, then any trailer, over
    /// teasers and the rest, in TMDb's order within each.
    /// </summary>
    /// <param name="trailers">The item's trailers on the web.</param>
    /// <returns>The trailer, else null with none on YouTube.</returns>
    public static RemoteTrailer? Best(IReadOnlyList<RemoteTrailer> trailers) =>
        trailers
            .Where(trailer => IsOnYouTube(trailer.Url))
            .OrderBy(Rank)
            .FirstOrDefault();

    /// <summary>Whether a link is a YouTube video's.</summary>
    /// <param name="url">The link.</param>
    /// <returns>Whether it's YouTube's.</returns>
    public static bool IsOnYouTube(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri)
        && uri.Scheme is "https" or "http"
        && uri.Host.ToLowerInvariant() is "youtube.com" or "www.youtube.com" or "m.youtube.com" or "youtu.be";

    private static int Rank(RemoteTrailer trailer)
    {
        var name = trailer.Name ?? string.Empty;
        if (!name.Contains("trailer", StringComparison.OrdinalIgnoreCase))
        {
            return 2;
        }

        return name.Contains("official", StringComparison.OrdinalIgnoreCase) ? 0 : 1;
    }
}
