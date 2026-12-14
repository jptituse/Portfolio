using Jellyfin.Data.Enums;
using Jellyfin.Database.Implementations.Enums;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Controller.Library;
using MediaBrowser.Controller.Providers;
using MediaBrowser.Model.Entities;
using MediaBrowser.Model.Globalization;
using MediaBrowser.Model.IO;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>What the trailers need of the server's library.</summary>
public interface ITrailerLibrary
{
    /// <summary>
    /// The movies and shows with no local trailer, each in a folder of its own: a movie sharing a folder
    /// with others can't have local trailers or clips, which the server finds only in a movie's own folder.
    /// </summary>
    /// <param name="movies">Whether to list movies.</param>
    /// <param name="shows">Whether to list shows.</param>
    /// <returns>The items.</returns>
    IReadOnlyList<TrailerCandidate> ItemsWithoutTrailers(bool movies, bool shows);

    /// <summary>The libraries' own folders, which a trailers folder never goes in.</summary>
    /// <returns>The folders.</returns>
    IReadOnlyCollection<string> LibraryFolders();

    /// <summary>
    /// The file a clip of the item is cut from: a movie's own, or a show's first episode's, else null where
    /// there's none ffmpeg can read as a file, or its streams aren't known.
    /// </summary>
    /// <param name="itemId">The movie or show.</param>
    /// <returns>The file.</returns>
    ClipSource? ClipSourceOf(Guid itemId);

    /// <summary>Has the server look at the item's folder again, so it finds the trailer or clip added there.</summary>
    /// <param name="itemId">The item.</param>
    void Refresh(Guid itemId);

    /// <summary>The item's own folder, where its <c>trailers</c> folder is, else null for an item gone.</summary>
    /// <param name="itemId">The movie or show.</param>
    /// <returns>The folder.</returns>
    string? FolderOf(Guid itemId);
}

/// <summary>The server's library, as the trailers need it.</summary>
public class TrailerLibrary : ITrailerLibrary
{
    private readonly ILibraryManager _libraryManager;
    private readonly IProviderManager _providerManager;
    private readonly IFileSystem _fileSystem;
    private readonly ILocalizationManager _localization;

    /// <summary>Initializes a new instance of the <see cref="TrailerLibrary"/> class.</summary>
    /// <param name="libraryManager">The server's library.</param>
    /// <param name="providerManager">What refreshes items.</param>
    /// <param name="fileSystem">The server's file system.</param>
    /// <param name="localization">The server's languages, by which a title's original language is matched.</param>
    public TrailerLibrary(ILibraryManager libraryManager, IProviderManager providerManager, IFileSystem fileSystem, ILocalizationManager localization)
    {
        _libraryManager = libraryManager;
        _providerManager = providerManager;
        _fileSystem = fileSystem;
        _localization = localization;
    }

    /// <inheritdoc />
    public IReadOnlyList<TrailerCandidate> ItemsWithoutTrailers(bool movies, bool shows)
    {
        BaseItemKind[] kinds = [.. movies ? [BaseItemKind.Movie] : Array.Empty<BaseItemKind>(), .. shows ? [BaseItemKind.Series] : Array.Empty<BaseItemKind>()];
        if (kinds.Length == 0)
        {
            return [];
        }

        // HasTrailer false is no local trailer, from Jellyfin 12.
        var items = _libraryManager.GetItemList(new InternalItemsQuery
        {
            IncludeItemTypes = kinds,
            Recursive = true,
            IsVirtualItem = false,
            HasTrailer = false,
        });
        return items
            .Where(item => item.IsFileProtocol && !item.IsInMixedFolder)
            .Select(item => new TrailerCandidate(
                item.Id,
                item.Name,
                item.ContainingFolderPath,
                item.RemoteTrailers.Select(trailer => new RemoteTrailer(trailer.Url, trailer.Name)).ToList()))
            .ToList();
    }

    /// <inheritdoc />
    public IReadOnlyCollection<string> LibraryFolders() =>
        _libraryManager.GetVirtualFolders().SelectMany(folder => folder.Locations).ToList();

    /// <inheritdoc />
    public ClipSource? ClipSourceOf(Guid itemId)
    {
        var video = _libraryManager.GetItemById(itemId) switch
        {
            Video movie => movie,
            Series series => FirstEpisode(series),
            _ => null,
        };
        // A plain file: not a disc's folder or image, nor a link to a stream.
        if (video is null
            || video.VideoType != VideoType.VideoFile
            || video.IsShortcut
            || !video.IsFileProtocol
            || video.RunTimeTicks is not > 0
            || !File.Exists(video.Path))
        {
            return null;
        }

        var streams = video.GetMediaStreams().OrderBy(stream => stream.Index).ToList();
        var picture = streams.FirstOrDefault(stream => stream.Type == MediaStreamType.Video && !stream.IsExternal && stream.Index == video.DefaultVideoStreamIndex)
            ?? streams.FirstOrDefault(stream => stream.Type == MediaStreamType.Video && !stream.IsExternal);
        if (picture is null)
        {
            return null;
        }

        var sounds = streams.Where(stream => stream.Type == MediaStreamType.Audio && !stream.IsExternal).ToList();
        var sound = OriginalSound(sounds, video.GetInheritedOriginalLanguage(), _localization.FindLanguageInfo);
        var videoIndex = FfmpegIndex(streams, picture);
        var audioIndex = sound is null ? -1 : FfmpegIndex(streams, sound);
        if (videoIndex < 0)
        {
            return null;
        }

        return new ClipSource(
            video.Path,
            TimeSpan.FromTicks(video.RunTimeTicks.Value),
            videoIndex,
            DynamicRange(picture.VideoRange, picture.BitDepth, picture.PixelFormat, picture.ColorTransfer),
            audioIndex < 0 ? null : audioIndex,
            picture.Width ?? 0,
            picture.Height ?? 0);
    }

    /// <inheritdoc />
    public string? FolderOf(Guid itemId) => _libraryManager.GetItemById(itemId)?.ContainingFolderPath;

    /// <inheritdoc />
    public void Refresh(Guid itemId) =>
        // A directory service of its own, so the folder is listed afresh rather than from the server's cache.
        _providerManager.QueueRefresh(itemId, new MetadataRefreshOptions(new DirectoryService(_fileSystem)), RefreshPriority.Low);

    /// <summary>
    /// The sound a clip has: in the title's original language (the owner's call), as the file marks a track
    /// original (Matroska's flag), else the track in <paramref name="originalLanguage"/>, the default one among
    /// several; else the file's default, else its first.
    /// </summary>
    /// <param name="sounds">The file's own tracks of sound, in Jellyfin's order.</param>
    /// <param name="originalLanguage">The title's original language, as its metadata has it: TMDb's two-letter
    /// code, or OMDb's name for it.</param>
    /// <param name="findLanguage">The server's language for a code or name, with its other codes and names.</param>
    /// <returns>The track, else null for a file without sound.</returns>
    internal static MediaStream? OriginalSound(IReadOnlyList<MediaStream> sounds, string? originalLanguage, Func<string, CultureDto?> findLanguage)
    {
        if (sounds.FirstOrDefault(stream => stream.IsOriginal) is { } marked)
        {
            return marked;
        }

        if (!string.IsNullOrWhiteSpace(originalLanguage))
        {
            // Tracks are named by ISO 639-2 codes ("eng", "fre"), and the title's language by another code or name.
            var names = new HashSet<string>(StringComparer.OrdinalIgnoreCase) { originalLanguage };
            if (findLanguage(originalLanguage) is { } culture)
            {
                names.UnionWith([culture.Name, culture.DisplayName, culture.TwoLetterISOLanguageName, .. culture.ThreeLetterISOLanguageNames]);
            }

            var original = sounds.Where(stream => stream.Language is { } language && names.Contains(language)).ToList();
            if ((original.FirstOrDefault(stream => stream.IsDefault) ?? original.FirstOrDefault()) is { } inLanguage)
            {
                return inLanguage;
            }
        }

        return sounds.FirstOrDefault(stream => stream.IsDefault) ?? sounds.FirstOrDefault();
    }

    /// <summary>
    /// A stream's number as ffmpeg numbers the file's own, as Jellyfin's <c>EncodingHelper.FindIndex</c> finds
    /// it: Jellyfin lists the files beside the media with the file's own streams, so it counts the streams
    /// before it from the same file.
    /// </summary>
    /// <param name="streams">The item's streams, in Jellyfin's order.</param>
    /// <param name="stream">One of them.</param>
    /// <returns>Its number, else -1.</returns>
    internal static int FfmpegIndex(IReadOnlyList<MediaStream> streams, MediaStream stream)
    {
        var index = 0;
        foreach (var other in streams)
        {
            if (ReferenceEquals(other, stream))
            {
                return index;
            }

            if (string.Equals(other.Path, stream.Path, StringComparison.Ordinal))
            {
                index++;
            }
        }

        return -1;
    }

    /// <summary>
    /// How a picture is encoded, as Jellyfin decides whether to tone-map it in software: HDR at 10 bits or
    /// more, HLG where its transfer says so.
    /// </summary>
    /// <param name="range">Its range, as Jellyfin reads it.</param>
    /// <param name="bitDepth">Its bit depth, if known.</param>
    /// <param name="pixelFormat">Its pixel format, which says its bit depth otherwise.</param>
    /// <param name="colorTransfer">Its transfer.</param>
    /// <returns>How it's encoded.</returns>
    internal static ClipDynamicRange DynamicRange(VideoRange range, int? bitDepth, string? pixelFormat, string? colorTransfer)
    {
        var isDeep = bitDepth is { } depth
            ? depth >= 10
            : pixelFormat is not null && (pixelFormat.Contains("p10", StringComparison.OrdinalIgnoreCase) || pixelFormat.Contains("p12", StringComparison.OrdinalIgnoreCase));
        if (range != VideoRange.HDR || !isDeep)
        {
            return ClipDynamicRange.Sdr;
        }

        return string.Equals(colorTransfer, "arib-std-b67", StringComparison.OrdinalIgnoreCase) ? ClipDynamicRange.Hlg : ClipDynamicRange.Pq;
    }

    /// <summary>A show's first episode, outside its specials.</summary>
    private Episode? FirstEpisode(Series series) =>
        _libraryManager.GetItemList(new InternalItemsQuery
        {
            AncestorIds = [series.Id],
            IncludeItemTypes = [BaseItemKind.Episode],
            IsVirtualItem = false,
            ParentIndexNumberNotEquals = 0,
            OrderBy = [(ItemSortBy.ParentIndexNumber, SortOrder.Ascending), (ItemSortBy.IndexNumber, SortOrder.Ascending)],
        })
        .OfType<Episode>()
        // Episodes with no season or number last, rather than SQL's nulls first.
        .OrderBy(episode => episode.ParentIndexNumber is null || episode.IndexNumber is null)
        .FirstOrDefault();
}
