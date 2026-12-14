using System.Globalization;
using System.Text.RegularExpressions;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>The part of a picture that isn't black bars, in pixels, which ffmpeg's crop filter keeps.</summary>
/// <param name="Width">How wide it is.</param>
/// <param name="Height">How tall it is.</param>
/// <param name="X">Where it starts from the left.</param>
/// <param name="Y">Where it starts from the top.</param>
internal sealed record PictureCrop(int Width, int Height, int X, int Y)
{
    /// <summary>Gets ffmpeg's filter that crops to it.</summary>
    public string Filter => string.Create(CultureInfo.InvariantCulture, $"crop={Width}:{Height}:{X}:{Y}");
}

/// <summary>
/// Black bars burned into a picture, found with ffmpeg's cropdetect, so what the plugin encodes is cropped to
/// what's between them (the owner's ask: Portfolio fills a card with a trailer without black bars, which it
/// can't do for bars in the picture itself). Widescreen trailers on YouTube are nearly all 16:9 with the bars
/// burned in, and so are many movie files a clip is cut from.
/// <para>
/// ffmpeg reads a few frames at each of several points of the video (<see cref="Arguments"/>), from the
/// keyframe before each, since VP9's decoder can't skip to keyframes alone, and reports for each frame the
/// first and last rows and columns that aren't black. A bar is what all but a tenth of the frames leave black
/// (<see cref="EdgeShare"/>), so dark scenes, logos on black and the odd full-frame title card don't move it;
/// then each axis is cropped by the smaller of its two bars on both sides, so a bar with subtitles in it is
/// kept, as is a picture that's merely dark at one edge. Bars under <see cref="SmallestBar"/> of the picture
/// are left, and a crop that would keep less than <see cref="LeastKept"/> of either side is taken for a
/// misreading. The numbers are mine.
/// </para>
/// </summary>
internal static partial class BlackBars
{
    /// <summary>The share of frames whose picture may reach into what's taken for a bar: about one in ten. Mine.</summary>
    public const double EdgeShare = 0.1;

    /// <summary>The smallest bar cropped, as a share of the picture's height or width. Mine.</summary>
    public const double SmallestBar = 0.01;

    /// <summary>The least of the picture's height or width a crop keeps. Mine.</summary>
    public const double LeastKept = 0.5;

    /// <summary>How few frames that aren't all black are too few to tell bars by. Mine.</summary>
    public const int FewestFrames = 4;

    /// <summary>How many frames are read at each point. Mine.</summary>
    public const int FramesEach = 3;

    /// <summary>How many points of a file are read: on a 10-core Mac, nine of a 4K VP9 trailer took 4 s. Mine.</summary>
    public const int FilePoints = 9;

    /// <summary>How many points of a trailer on YouTube are read, each asked for from YouTube's servers. Mine.</summary>
    public const int StreamPoints = 5;

    /// <summary>How long ffmpeg may take to read a file's points.</summary>
    public static readonly TimeSpan Timeout = TimeSpan.FromMinutes(5);

    /// <summary>How long ffmpeg may take to read a trailer's points on YouTube before it's streamed with its bars. Mine.</summary>
    public static readonly TimeSpan StreamTimeout = TimeSpan.FromSeconds(20);

    /// <summary>
    /// cropdetect on each frame on its own (<c>reset=1</c>), from the first, at 24 of 255 (ffmpeg's own
    /// default limit, as a share so it holds for 10-bit pictures too), and rounded to even sizes.
    /// </summary>
    private const string Detection = "cropdetect=limit=0.094:round=2:reset=1:skip=0";

    /// <summary>
    /// <paramref name="count"/> points spread evenly through <paramref name="length"/> from
    /// <paramref name="start"/>, each in the middle of its share, so none is at the very start or end, where
    /// trailers have their logos and title cards.
    /// </summary>
    /// <param name="start">Where the part read starts.</param>
    /// <param name="length">How long it is.</param>
    /// <param name="count">How many points.</param>
    /// <returns>The points.</returns>
    public static IReadOnlyList<TimeSpan> Points(TimeSpan start, TimeSpan length, int count) =>
        length <= TimeSpan.Zero || count <= 0
            ? []
            : Enumerable.Range(0, count).Select(index => start + (length * ((index + 0.5) / count))).ToList();

    /// <summary>
    /// ffmpeg's arguments to read <see cref="FramesEach"/> frames at each of <paramref name="points"/> of
    /// <paramref name="input"/> into cropdetect, in one run: each point is an input of its own, seeking to the
    /// keyframe before it, and each an output to nothing.
    /// </summary>
    /// <param name="input">The file, or a video on the web.</param>
    /// <param name="points">Where to read.</param>
    /// <param name="stream">The picture, as ffmpeg names an input's streams.</param>
    /// <param name="inputOptions">How each input is read, such as the headers it's asked for with.</param>
    /// <returns>The arguments.</returns>
    public static IReadOnlyList<string> Arguments(string input, IReadOnlyList<TimeSpan> points, string stream = "v:0", IReadOnlyList<string>? inputOptions = null)
    {
        List<string> arguments = ["-hide_banner", "-nostdin", "-loglevel", "info"];
        foreach (var point in points)
        {
            arguments.AddRange(inputOptions ?? []);
            arguments.AddRange(["-ss", Seconds(point), "-noaccurate_seek", "-i", input]);
        }

        for (var index = 0; index < points.Count; index++)
        {
            arguments.AddRange(
            [
                "-map", string.Create(CultureInfo.InvariantCulture, $"{index}:{stream}"),
                "-frames:v", FramesEach.ToString(CultureInfo.InvariantCulture),
                "-vf", Detection,
                "-an", "-sn", "-dn",
                "-f", "null", "-",
            ]);
        }

        return arguments;
    }

    /// <summary>
    /// The part of <paramref name="input"/>'s <paramref name="width"/> by <paramref name="height"/> picture
    /// between its black bars, read at <paramref name="points"/> by <paramref name="ffmpeg"/>, else null with
    /// none, or where ffmpeg couldn't read it.
    /// </summary>
    /// <param name="processRunner">What runs ffmpeg.</param>
    /// <param name="ffmpeg">The server's ffmpeg.</param>
    /// <param name="input">The file, or a video on the web.</param>
    /// <param name="points">Where to read.</param>
    /// <param name="width">The picture's width.</param>
    /// <param name="height">The picture's height.</param>
    /// <param name="timeout">How long ffmpeg may take.</param>
    /// <param name="cancellationToken">Stops it.</param>
    /// <param name="stream">The picture, as ffmpeg names an input's streams.</param>
    /// <param name="inputOptions">How each input is read, such as the headers it's asked for with.</param>
    /// <returns>The crop.</returns>
    public static async Task<PictureCrop?> FindAsync(
        IProcessRunner processRunner,
        string ffmpeg,
        string input,
        IReadOnlyList<TimeSpan> points,
        int width,
        int height,
        TimeSpan timeout,
        CancellationToken cancellationToken,
        string stream = "v:0",
        IReadOnlyList<string>? inputOptions = null)
    {
        if (points.Count == 0 || width <= 0 || height <= 0)
        {
            return null;
        }

        var result = await processRunner.RunAsync(ffmpeg, Arguments(input, points, stream, inputOptions), timeout, cancellationToken).ConfigureAwait(false);
        return result.ExitCode == 0 ? Crop(result.Error, width, height) : null;
    }

    /// <summary>Whether <paramref name="arguments"/> are <see cref="Arguments"/>' rather than an encoding's.</summary>
    /// <param name="arguments">ffmpeg's arguments.</param>
    /// <returns>Whether they look for bars.</returns>
    public static bool IsDetection(IReadOnlyList<string> arguments) => arguments.Contains(Detection);

    /// <summary>The part of a <paramref name="width"/> by <paramref name="height"/> picture between its bars, else null with none.</summary>
    /// <param name="output">What ffmpeg wrote to its standard error running <see cref="Arguments"/>.</param>
    /// <param name="width">The picture's width.</param>
    /// <param name="height">The picture's height.</param>
    /// <returns>The crop.</returns>
    public static PictureCrop? Crop(string output, int width, int height)
    {
        if (width <= 0 || height <= 0)
        {
            return null;
        }

        List<(int X1, int X2, int Y1, int Y2)> frames = [];
        foreach (Match match in Frame().Matches(output))
        {
            var frame = (X1: Number(match, "x1"), X2: Number(match, "x2"), Y1: Number(match, "y1"), Y2: Number(match, "y2"));
            // An all-black frame, which cropdetect reports inside out, says nothing of where the bars are.
            if (frame.X1 <= frame.X2 && frame.Y1 <= frame.Y2)
            {
                frames.Add(frame);
            }
        }

        if (frames.Count < FewestFrames)
        {
            return null;
        }

        var top = Low(frames.Select(frame => frame.Y1));
        var bottom = height - 1 - High(frames.Select(frame => frame.Y2));
        var left = Low(frames.Select(frame => frame.X1));
        var right = width - 1 - High(frames.Select(frame => frame.X2));
        var vertical = Bar(Math.Min(top, bottom), height);
        var horizontal = Bar(Math.Min(left, right), width);
        var kept = new PictureCrop(width - (2 * horizontal), height - (2 * vertical), horizontal, vertical);
        if ((vertical == 0 && horizontal == 0) || kept.Width < LeastKept * width || kept.Height < LeastKept * height)
        {
            return null;
        }

        return kept;
    }

    // A bar to crop, rounded down to an even size, else 0 for one too small.
    private static int Bar(int size, int side) => size >= SmallestBar * side ? size / 2 * 2 : 0;

    // What all but EdgeShare of the frames start at or after.
    private static int Low(IEnumerable<int> values)
    {
        var sorted = values.Order().ToList();
        return sorted[(int)Math.Floor(EdgeShare * (sorted.Count - 1))];
    }

    // What all but EdgeShare of the frames end at or before.
    private static int High(IEnumerable<int> values)
    {
        var sorted = values.Order().ToList();
        return sorted[(int)Math.Ceiling((1 - EdgeShare) * (sorted.Count - 1))];
    }

    private static int Number(Match match, string name) => int.Parse(match.Groups[name].Value, CultureInfo.InvariantCulture);

    private static string Seconds(TimeSpan time) => time.TotalSeconds.ToString("0.###", CultureInfo.InvariantCulture);

    // As ffmpeg's cropdetect logs each frame: "x1:0 x2:1919 y1:138 y2:941 w:1920 h:804 ...".
    [GeneratedRegex(@"x1:(?<x1>-?\d+) x2:(?<x2>-?\d+) y1:(?<y1>-?\d+) y2:(?<y2>-?\d+) ", RegexOptions.CultureInvariant)]
    private static partial Regex Frame();
}
