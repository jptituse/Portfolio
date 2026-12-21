using System.Text.RegularExpressions;

namespace Jellyfin.Plugin.Portfolio.Seerr;

/// <summary>
/// The routes of Seerr's API (under <c>/api/v1</c>) the plugin passes on for Portfolio's apps, and no others:
/// those the apps ask, read from their Seerr client. Everything else, such as signing in or out, Seerr's
/// settings and its users, is turned away, so the API key the plugin holds reaches nothing the apps don't
/// need. Seerr still checks each against the person's own permissions, as they're who it acts as.
/// </summary>
internal static partial class SeerrRoutes
{
    /// <summary>Whether <paramref name="method"/> of <paramref name="path"/>, under <c>/api/v1</c>, is passed on.</summary>
    /// <param name="method">The HTTP method.</param>
    /// <param name="path">The path, without a leading slash or a query, such as <c>movie/603</c>.</param>
    /// <returns>Whether it's passed on.</returns>
    public static bool IsAllowed(string method, string path) => method.ToUpperInvariant() switch
    {
        "GET" => ReadRoute().IsMatch(path),
        "POST" => RequestRoute().IsMatch(path) || DecisionRoute().IsMatch(path) || IssueRoute().IsMatch(path),
        "PUT" => EditRoute().IsMatch(path),
        _ => false,
    };

    /// <summary>What the apps read: Seerr's status, who they are, Seerr's public settings, titles, people,
    /// collections, lists, genres, search, Radarr's and Sonarr's servers, requests, and an issue someone
    /// reported, to follow it until it's marked fixed.</summary>
    [GeneratedRegex(
        @"^(status|settings/public|auth/me|(movie|tv)/\d+(/(ratings|recommendations|similar))?|person/\d+/combined_credits|collection/\d+|discover/(trending|movies|tv)|genres/(movie|tv)|search|service/(radarr|sonarr)(/\d+)?|request(/\d+)?|issue/\d+)$",
        RegexOptions.CultureInvariant)]
    private static partial Regex ReadRoute();

    /// <summary>Asking for a title.</summary>
    [GeneratedRegex(@"^request$", RegexOptions.CultureInvariant)]
    private static partial Regex RequestRoute();

    /// <summary>Approving or declining a request.</summary>
    [GeneratedRegex(@"^request/\d+/(approve|decline)$", RegexOptions.CultureInvariant)]
    private static partial Regex DecisionRoute();

    /// <summary>Reporting a title's missing or wrong audio or subtitles, as an issue for whoever runs Seerr.</summary>
    [GeneratedRegex(@"^issue$", RegexOptions.CultureInvariant)]
    private static partial Regex IssueRoute();

    /// <summary>Changing where a pending request goes before approving it.</summary>
    [GeneratedRegex(@"^request/\d+$", RegexOptions.CultureInvariant)]
    private static partial Regex EditRoute();
}
