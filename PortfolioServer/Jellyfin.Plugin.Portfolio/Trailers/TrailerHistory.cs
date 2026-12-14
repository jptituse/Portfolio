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
public sealed record ClipRecord(string Source, string? Path, DateTimeOffset At)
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

    private sealed record TrailerRecord(string Url, TrailerOutcome Outcome, DateTimeOffset At);

    private sealed class Records
    {
        public Dictionary<Guid, TrailerRecord> Trailers { get; init; } = [];

        public Dictionary<Guid, ClipRecord> Clips { get; init; } = [];
    }
}
