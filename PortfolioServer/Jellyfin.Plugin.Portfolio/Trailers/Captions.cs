using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>A language a trailer's captions are fetched in.</summary>
/// <param name="Code">
/// The server's code for it, as a user's preferred subtitle language has it, such as <c>spa</c>: a caption file
/// is named with it, so the server reads it back as the subtitles' language, which the app matches against the
/// profile's.
/// </param>
/// <param name="YouTubeCodes">YouTube's codes for it, such as <c>es</c>, with any YouTube has in their place (Hebrew's <c>iw</c>).</param>
public sealed record CaptionLanguage(string Code, IReadOnlyList<string> YouTubeCodes);

/// <summary>The languages the server's users see subtitles in.</summary>
public interface ICaptionLanguages
{
    /// <summary>Each user's preferred subtitle language, as the server has it, else null for one with none.</summary>
    /// <returns>A language for each user.</returns>
    IReadOnlyList<string?> UserPreferences();

    /// <summary>The two-letter code (ISO 639-1) of a language as the server names it, else null where it has none.</summary>
    /// <param name="language">The language, such as <c>spa</c>.</param>
    /// <returns>Its two-letter code, such as <c>es</c>.</returns>
    string? TwoLetterCode(string language);
}

/// <summary>
/// YouTube's captions for a trailer, in the languages its viewers see subtitles in: yt-dlp fetches them in
/// YouTube's own format (<c>json3</c>, as YouTube's player asks for them), and they're kept as SRT, which the
/// server reads beside a trailer and the app's player draws. Captions someone uploaded come first, then
/// YouTube's own, made by speech recognition, or translated by machine from them or from what someone uploaded
/// (the owner's call: auto-translated ones are fine).
/// </summary>
internal static partial class Captions
{
    /// <summary>The most languages a downloaded trailer's captions are fetched in, those the most users see first, mine.</summary>
    internal const int MostLanguages = 4;

    /// <summary>
    /// The language for a user with no preferred subtitle language: English, as the app shows subtitles in
    /// without one.
    /// </summary>
    internal const string DefaultLanguage = "eng";

    /// <summary>The format captions are fetched in: YouTube's own, as its player asks for them, which yt-dlp lists for every language.</summary>
    internal const string Format = "json3";

    /// <summary>
    /// Codes YouTube has in place of ISO 639-1's, or beside them: it still names Hebrew, Yiddish, Indonesian
    /// and Javanese by their old codes, and Filipino by ISO 639-2's.
    /// </summary>
    private static readonly Dictionary<string, string[]> _youTubeAliases = new(StringComparer.OrdinalIgnoreCase)
    {
        ["he"] = ["he", "iw"],
        ["yi"] = ["yi", "ji"],
        ["id"] = ["id", "in"],
        ["jv"] = ["jv", "jw"],
        ["tl"] = ["tl", "fil"],
        ["fil"] = ["fil", "tl"],
        ["nb"] = ["nb", "no"],
        ["no"] = ["no", "nb"],
    };

    /// <summary>
    /// The languages to fetch a downloaded trailer's captions in: each user's preferred subtitle language, else
    /// <see cref="DefaultLanguage"/>, those the most users see first, at most <see cref="MostLanguages"/>.
    /// </summary>
    /// <param name="languages">The server's users' languages.</param>
    /// <returns>The languages, leaving out any YouTube has no code for.</returns>
    public static IReadOnlyList<CaptionLanguage> Wanted(ICaptionLanguages languages) =>
        languages.UserPreferences()
            .Select(language => string.IsNullOrWhiteSpace(language) ? DefaultLanguage : language.Trim().ToLowerInvariant())
            .Select((language, order) => (language, order))
            .GroupBy(entry => entry.language, StringComparer.Ordinal)
            .OrderByDescending(group => group.Count())
            .ThenBy(group => group.Min(entry => entry.order))
            .Select(group => Language(languages, group.Key))
            .OfType<CaptionLanguage>()
            .Take(MostLanguages)
            .ToList();

    /// <summary>A language as the server names it, with YouTube's codes for it, else null where YouTube has none.</summary>
    /// <param name="languages">The server's languages.</param>
    /// <param name="code">The language, such as <c>spa</c>.</param>
    /// <returns>The language.</returns>
    public static CaptionLanguage? Language(ICaptionLanguages languages, string code)
    {
        var normalized = code.Trim().ToLowerInvariant();
        if (!IsLanguageCode(normalized))
        {
            return null;
        }

        var twoLetter = languages.TwoLetterCode(normalized)?.Trim().ToLowerInvariant();
        var youTube = string.IsNullOrEmpty(twoLetter) ? normalized : twoLetter;
        if (youTube.Length < 2 || youTube.Length > 3)
        {
            return null;
        }

        return new CaptionLanguage(normalized, _youTubeAliases.TryGetValue(youTube, out var aliases) ? aliases : [youTube]);
    }

    /// <summary>Whether <paramref name="code"/> can be a language's code, as the app sends it or a file is named with it.</summary>
    /// <param name="code">The code.</param>
    /// <returns>Whether it can.</returns>
    public static bool IsLanguageCode(string code) => LanguageCode().IsMatch(code);

    /// <summary>
    /// Which of a video's captions to fetch for each language, from yt-dlp's JSON of it: one someone uploaded
    /// in the language (by its first subtag, so <c>es-419</c> is Spanish), the one named just so first; else
    /// YouTube's own in it, made by speech recognition or translated from them (<c>es</c>), then its speech
    /// recognition's original (<c>es-orig</c>), then one translated from captions someone uploaded
    /// (<c>es-en</c>). A language with none is left out.
    /// </summary>
    /// <param name="info">yt-dlp's JSON of the video.</param>
    /// <param name="languages">The languages.</param>
    /// <returns>yt-dlp's name of the captions to fetch, by the server's code of the language.</returns>
    public static IReadOnlyDictionary<string, string> Choose(string info, IReadOnlyList<CaptionLanguage> languages)
    {
        var chosen = new Dictionary<string, string>(StringComparer.Ordinal);
        List<string> uploaded, automatic;
        try
        {
            using var document = JsonDocument.Parse(info);
            uploaded = Keys(document.RootElement, "subtitles");
            automatic = Keys(document.RootElement, "automatic_captions");
        }
        catch (JsonException)
        {
            return chosen;
        }

        foreach (var language in languages)
        {
            var codes = language.YouTubeCodes.Select(code => code.ToLowerInvariant()).ToHashSet(StringComparer.Ordinal);
            bool IsIn(string key) => codes.Contains(PrimarySubtag(key));
            bool IsExactly(string key) => codes.Contains(key.ToLowerInvariant());
            var key = uploaded.Where(IsIn).OrderBy(key => IsExactly(key) ? 0 : 1).FirstOrDefault()
                ?? automatic.FirstOrDefault(IsExactly)
                ?? automatic.FirstOrDefault(key => codes.Contains(key.ToLowerInvariant().Replace("-orig", string.Empty, StringComparison.Ordinal)) && key.EndsWith("-orig", StringComparison.OrdinalIgnoreCase))
                ?? automatic.FirstOrDefault(key => IsIn(key) && !key.EndsWith("-orig", StringComparison.OrdinalIgnoreCase));
            if (key is not null)
            {
                chosen[language.Code] = key;
            }
        }

        return chosen;
    }

    /// <summary>
    /// When the links to the chosen captions in yt-dlp's JSON stop working (YouTube's <c>expire</c>), the
    /// soonest of them, else null where none says.
    /// </summary>
    /// <param name="info">yt-dlp's JSON of the video.</param>
    /// <param name="keys">yt-dlp's names of the captions.</param>
    /// <returns>When.</returns>
    public static DateTimeOffset? Expiry(string info, IEnumerable<string> keys)
    {
        try
        {
            using var document = JsonDocument.Parse(info);
            DateTimeOffset? soonest = null;
            foreach (var key in keys)
            {
                foreach (var group in new[] { "subtitles", "automatic_captions" })
                {
                    if (!document.RootElement.TryGetProperty(group, out var captions)
                        || captions.ValueKind != JsonValueKind.Object
                        || !captions.TryGetProperty(key, out var formats)
                        || formats.ValueKind != JsonValueKind.Array)
                    {
                        continue;
                    }

                    foreach (var format in formats.EnumerateArray())
                    {
                        if (format.TryGetProperty("url", out var url)
                            && url.GetString() is { } link
                            && ExpireParameter().Match(link) is { Success: true } match
                            && long.TryParse(match.Groups[1].Value, NumberStyles.None, CultureInfo.InvariantCulture, out var seconds))
                        {
                            var expiry = DateTimeOffset.FromUnixTimeSeconds(seconds);
                            soonest = soonest is null || expiry < soonest ? expiry : soonest;
                        }
                    }
                }
            }

            return soonest;
        }
        catch (Exception exception) when (exception is JsonException or ArgumentOutOfRangeException)
        {
            return null;
        }
    }

    /// <summary>
    /// YouTube's captions (<c>json3</c>) as SRT, else null where there are none. YouTube's speech recognition
    /// rolls its lines up, each showing on until the one after next starts, so each caption ends as the next
    /// starts and only one shows at a time; the lines it appends to a window, which hold only a line break, are
    /// left out.
    /// </summary>
    /// <param name="json3">YouTube's captions.</param>
    /// <returns>The captions as SRT.</returns>
    public static string? ToSrt(string json3)
    {
        var cues = new List<(long Start, long End, string Text)>();
        try
        {
            using var document = JsonDocument.Parse(json3);
            if (!document.RootElement.TryGetProperty("events", out var events) || events.ValueKind != JsonValueKind.Array)
            {
                return null;
            }

            foreach (var caption in events.EnumerateArray())
            {
                if (caption.ValueKind != JsonValueKind.Object
                    || !caption.TryGetProperty("segs", out var segments)
                    || segments.ValueKind != JsonValueKind.Array
                    || (caption.TryGetProperty("aAppend", out var append) && append.ValueKind == JsonValueKind.Number && append.GetInt32() == 1)
                    || !caption.TryGetProperty("tStartMs", out var startValue)
                    || !startValue.TryGetInt64(out var start))
                {
                    continue;
                }

                var text = new StringBuilder();
                foreach (var segment in segments.EnumerateArray())
                {
                    if (segment.ValueKind == JsonValueKind.Object && segment.TryGetProperty("utf8", out var words) && words.GetString() is { } part)
                    {
                        text.Append(part);
                    }
                }

                var lines = text.ToString()
                    .Replace("\r", string.Empty, StringComparison.Ordinal)
                    .Split('\n')
                    .Select(line => Spaces().Replace(line, " ").Trim())
                    .Where(line => line.Length > 0)
                    .ToList();
                if (lines.Count == 0)
                {
                    continue;
                }

                var length = caption.TryGetProperty("dDurationMs", out var durationValue) && durationValue.TryGetInt64(out var duration) ? duration : 0;
                cues.Add((start, start + Math.Max(0, length), string.Join('\n', lines)));
            }
        }
        catch (Exception exception) when (exception is JsonException or InvalidOperationException or FormatException)
        {
            return null;
        }

        cues.Sort((first, second) => first.Start.CompareTo(second.Start));
        var srt = new StringBuilder();
        var number = 0;
        for (var index = 0; index < cues.Count; index++)
        {
            var (start, end, text) = cues[index];
            if (index + 1 < cues.Count && cues[index + 1].Start > start)
            {
                end = Math.Min(end, cues[index + 1].Start);
            }

            if (end <= start)
            {
                continue;
            }

            number++;
            srt.Append(number.ToString(CultureInfo.InvariantCulture)).Append('\n')
                .Append(Timestamp(start)).Append(" --> ").Append(Timestamp(end)).Append('\n')
                .Append(text).Append("\n\n");
        }

        return number > 0 ? srt.ToString() : null;
    }

    /// <summary>The file a trailer's captions in a language are kept in, beside it: <c>Trailer.spa.srt</c>, which the server reads as Spanish.</summary>
    /// <param name="folder">The trailer's folder.</param>
    /// <param name="name">The trailer's name, before its extension.</param>
    /// <param name="code">The language, as the server names it.</param>
    /// <returns>The file.</returns>
    public static string FileOf(string folder, string name, string code) => Path.Combine(folder, $"{name}.{code}.srt");

    private static List<string> Keys(JsonElement info, string group) =>
        info.TryGetProperty(group, out var captions) && captions.ValueKind == JsonValueKind.Object
            ? captions.EnumerateObject()
                .Where(entry => IsCaptionKey(entry.Name) && HasFormat(entry.Value))
                .Select(entry => entry.Name)
                .ToList()
            : [];

    private static bool HasFormat(JsonElement formats) =>
        formats.ValueKind == JsonValueKind.Array
        && formats.EnumerateArray().Any(format =>
            format.ValueKind == JsonValueKind.Object
            && format.TryGetProperty("ext", out var ext)
            && ext.GetString() == Format);

    /// <summary>Whether yt-dlp's name of captions is safe to hand it back as a pattern: letters, digits and dashes.</summary>
    /// <param name="key">The name.</param>
    /// <returns>Whether it is.</returns>
    internal static bool IsCaptionKey(string key) => CaptionKey().IsMatch(key);

    private static string PrimarySubtag(string key)
    {
        var dash = key.IndexOf('-', StringComparison.Ordinal);
        return (dash < 0 ? key : key[..dash]).ToLowerInvariant();
    }

    private static string Timestamp(long milliseconds)
    {
        var time = TimeSpan.FromMilliseconds(milliseconds);
        return string.Create(CultureInfo.InvariantCulture, $"{(int)time.TotalHours:00}:{time.Minutes:00}:{time.Seconds:00},{time.Milliseconds:000}");
    }

    [GeneratedRegex("^[a-z]{2,3}(-[a-z0-9]{2,8})?$")]
    private static partial Regex LanguageCode();

    [GeneratedRegex("^[A-Za-z0-9]{2,8}(-[A-Za-z0-9]{1,8}){0,3}$")]
    private static partial Regex CaptionKey();

    [GeneratedRegex(@"[?&]expire=(\d+)")]
    private static partial Regex ExpireParameter();

    [GeneratedRegex(@"[ \t ]+")]
    private static partial Regex Spaces();
}
