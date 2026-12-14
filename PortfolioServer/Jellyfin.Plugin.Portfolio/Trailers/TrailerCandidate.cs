namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>A trailer the server knows only as a link, as TMDb gives them: usually on YouTube.</summary>
/// <param name="Url">Where it is.</param>
/// <param name="Name">What TMDb calls it, such as "Official Trailer".</param>
public sealed record RemoteTrailer(string Url, string? Name);

/// <summary>A movie or show with no local trailer, in a folder of its own, which may get one, or a clip.</summary>
/// <param name="Id">The server's item.</param>
/// <param name="Name">Its title, for the log.</param>
/// <param name="Folder">Its own folder, where a <c>trailers</c> folder makes a local trailer of it, and a
/// <c>clips</c> folder a clip.</param>
/// <param name="RemoteTrailers">Its trailers on the web, if any.</param>
public sealed record TrailerCandidate(Guid Id, string Name, string Folder, IReadOnlyList<RemoteTrailer> RemoteTrailers);
