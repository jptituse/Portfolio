using System.Text.Json;
using System.Text.Json.Serialization;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>What became of an item's trailer, for good.</summary>
public enum TrailerOutcome
{
    /// <summary>It was downloaded into the item's folder.</summary>
    Downloaded,

    /// <summary>A video was in the item's <c>trailers</c> folder already, which the server was asked to look at.</summary>
    Found,

    /// <summary>YouTube won't give it, such as one removed, or yt-dlp downloaded nothing.</summary>
    Unavailable,
}

/// <summary>A clip made of an item, or tried.</summary>
/// <param name="Source">The file it was cut from.</param>
/// <param name="Path">The clip, else null where ffmpeg couldn't make it.</param>
/// <param name="At">When.</param>
/// <param name="LooksForBars">
/// Whether it was made, or looked at since, without black bars burned into its source's picture (<see
/// cref="BlackBars"/>): false for one made before the plugin cropped them, which is made again without them.
/// </param>
public sealed record ClipRecord(string Source, string? Path, DateTimeOffset At, bool LooksForBars = false)
{
    /// <summary>Gets a value indicating whether it was made.</summary>
    [JsonIgnore]
    public bool WasMade => Path is not null;
}

/// <summary>
/// What became of each item's trailer, and its clip, kept in the plugin's data folder, so a run doesn't ask
/// YouTube again for what it has given, or won't give, or cut a clip again. A trailer or clip someone
/// deletes isn't made again, and an item whose trailer changes on TMDb is tried afresh.
/// </summary>
public sealed class TrailerHistory
{
    private static readonly JsonSerializerOptions _options = new()
    {
        WriteIndented = true,
        Converters = { new JsonStringEnumConverter() },
    };

    private readonly string _path;
    private readonly Records _records;

    private TrailerHistory(string path, Records records)
    {
        _path = path;
        _records = records;
    }

    /// <summary>Reads the history at <paramref name="path"/>, else starts one.</summary>
    /// <param name="path">Its file.</param>
    /// <returns>The history.</returns>
    public static TrailerHistory Load(string path)
    {
        Records? records = null;
        if (File.Exists(path))
        {
            try
            {
                records = JsonSerializer.Deserialize<Records>(File.ReadAllText(path), _options);
            }
            catch (JsonException)
            {
                // A file that can't be read is started over: the worst that happens is asking again.
            }
        }

        return new TrailerHistory(path, records ?? new Records());
    }

    /// <summary>Whether this trailer of the item's has had its outcome.</summary>
    /// <param name="itemId">The item.</param>
    /// <param name="url">Its trailer.</param>
    /// <returns>Whether nothing's left to do for it.</returns>
    public bool IsSettled(Guid itemId, string url) =>
        _records.Trailers.TryGetValue(itemId, out var entry) && entry.Url == url;

    /// <summary>The outcome an item's trailer had, else null.</summary>
    /// <param name="itemId">The item.</param>
    /// <returns>Its outcome.</returns>
    public TrailerOutcome? OutcomeOf(Guid itemId) =>
        _records.Trailers.TryGetValue(itemId, out var entry) ? entry.Outcome : null;

    /// <summary>
    /// The items whose trailer was downloaded and whose picture hasn't been looked at since (<see
    /// cref="TrailerConversion"/>), including those downloaded before the server converted them.
    /// </summary>
    /// <returns>The items.</returns>
    public IReadOnlyList<Guid> DownloadsToConvert() =>
        _records.Trailers
            .Where(entry => entry.Value is { Outcome: TrailerOutcome.Downloaded, Conversion: null })
            .Select(entry => entry.Key)
            .ToList();

    /// <summary>
    /// The trailers downloaded here whose captions haven't been asked for in all of <paramref name="languages"/>,
    /// such as those downloaded before the plugin fetched captions, or since someone chose another language.
    /// </summary>
    /// <param name="languages">The languages, as the server names them.</param>
    /// <returns>Each one's item and trailer.</returns>
    public IReadOnlyList<(Guid ItemId, string Url)> DownloadsWantingCaptions(IReadOnlyCollection<string> languages) =>
        languages.Count == 0
            ? []
            : _records.Trailers
                .Where(entry => entry.Value.Outcome == TrailerOutcome.Downloaded
                    && !languages.All(language => entry.Value.Captions?.Contains(language, StringComparer.Ordinal) == true))
                .Select(entry => (entry.Key, entry.Value.Url))
                .ToList();

    /// <summary>The languages a downloaded trailer's captions were asked for in, else null where they weren't.</summary>
    /// <param name="itemId">The item.</param>
    /// <returns>The languages.</returns>
    public IReadOnlyList<string>? CaptionsOf(Guid itemId) =>
        _records.Trailers.TryGetValue(itemId, out var entry) ? entry.Captions : null;

    /// <summary>Notes that a downloaded trailer's captions were asked for in <paramref name="languages"/>, with those asked for before.</summary>
    /// <param name="itemId">The item.</param>
    /// <param name="languages">The languages, as the server names them.</param>
    public void RecordCaptions(Guid itemId, IEnumerable<string> languages)
    {
        if (_records.Trailers.TryGetValue(itemId, out var entry))
        {
            var all = (entry.Captions ?? []).Concat(languages).Distinct(StringComparer.Ordinal).Order(StringComparer.Ordinal).ToList();
            _records.Trailers[itemId] = entry with { Captions = all };
            Save();
        }
    }

    /// <summary>What became of a downloaded trailer's picture, else null where it hasn't been looked at.</summary>
    /// <param name="itemId">The item.</param>
    /// <returns>Its outcome.</returns>
    public TrailerConversionOutcome? ConversionOf(Guid itemId) =>
        _records.Trailers.TryGetValue(itemId, out var entry) ? entry.Conversion : null;

    /// <summary>Notes what became of an item's downloaded trailer's picture, and saves the history at once.</summary>
    /// <param name="itemId">The item.</param>
    /// <param name="outcome">What became of it.</param>
    public void RecordConversion(Guid itemId, TrailerConversionOutcome outcome)
    {
        if (_records.Trailers.TryGetValue(itemId, out var entry))
        {
            _records.Trailers[itemId] = entry with { Conversion = outcome };
            Save();
        }
    }

    /// <summary>Notes the outcome of an item's trailer, and saves the history at once.</summary>
    /// <param name="itemId">The item.</param>
    /// <param name="url">Its trailer.</param>
    /// <param name="outcome">What became of it.</param>
    /// <param name="at">When.</param>
    public void Record(Guid itemId, string url, TrailerOutcome outcome, DateTimeOffset at)
    {
        _records.Trailers[itemId] = new TrailerRecord(url, outcome, at);
        Save();
    }

    /// <summary>The clip made of an item, or tried, else null.</summary>
    /// <param name="itemId">The item.</param>
    /// <returns>Its clip.</returns>
    public ClipRecord? ClipOf(Guid itemId) => _records.Clips.GetValueOrDefault(itemId);

    /// <summary>Notes a clip made of an item, or tried, and saves the history at once.</summary>
    /// <param name="itemId">The item.</param>
    /// <param name="clip">The clip.</param>
    public void RecordClip(Guid itemId, ClipRecord clip)
    {
        _records.Clips[itemId] = clip;
        Save();
    }

    /// <summary>Forgets an item's clip, once a trailer has taken its place, and saves the history at once.</summary>
    /// <param name="itemId">The item.</param>
    public void ForgetClip(Guid itemId)
    {
        if (_records.Clips.Remove(itemId))
        {
            Save();
        }
    }

    private void Save()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
        var temporary = _path + ".saving";
        File.WriteAllText(temporary, JsonSerializer.Serialize(_records, _options));
        File.Move(temporary, _path, overwrite: true);
    }

    /// <param name="Captions">The languages its captions were asked for in, as the server names them, those
    /// YouTube has none in included; null for one downloaded before the plugin fetched captions.</param>
    private sealed record TrailerRecord(string Url, TrailerOutcome Outcome, DateTimeOffset At, TrailerConversionOutcome? Conversion = null, IReadOnlyList<string>? Captions = null);

    private sealed class Records
    {
        public Dictionary<Guid, TrailerRecord> Trailers { get; init; } = [];

        public Dictionary<Guid, ClipRecord> Clips { get; init; } = [];
    }
}
