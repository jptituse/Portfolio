namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>How a video's picture is encoded, as far as making an SDR clip of it goes.</summary>
public enum ClipDynamicRange
{
    /// <summary>SDR, which is encoded as it is.</summary>
    Sdr,

    /// <summary>
    /// HDR with PQ: HDR10, HDR10+ and Dolby Vision, whose profile 5, with no HDR10 under it, tonemapx
    /// reshapes itself.
    /// </summary>
    Pq,

    /// <summary>HDR with HLG.</summary>
    Hlg,
}

/// <summary>The file a clip is cut from: a movie's own, or a show's first episode's.</summary>
/// <param name="Path">The file.</param>
/// <param name="Runtime">How long it plays.</param>
/// <param name="VideoStream">Its picture, as ffmpeg numbers the file's streams.</param>
/// <param name="DynamicRange">How its picture is encoded.</param>
/// <param name="AudioStream">Its sound, as ffmpeg numbers the file's streams, else null with none.</param>
/// <param name="Width">Its picture's width, else 0 where the server doesn't know it.</param>
/// <param name="Height">Its picture's height, else 0 where the server doesn't know it.</param>
public sealed record ClipSource(string Path, TimeSpan Runtime, int VideoStream, ClipDynamicRange DynamicRange, int? AudioStream, int Width = 0, int Height = 0);

/// <summary>How the server tone-maps HDR into SDR in software, from its own playback settings.</summary>
/// <param name="Algorithm">tonemapx's curve, such as bt2390.</param>
/// <param name="Desat">How much highlights are desaturated.</param>
/// <param name="Peak">The signal's peak, for sources that don't say.</param>
/// <param name="Param">The curve's parameter, else 0.</param>
/// <param name="Range">The output's range, tv or pc, else auto.</param>
public sealed record ToneMapping(string Algorithm, double Desat, double Peak, double Param, string Range)
{
    /// <summary>Gets Jellyfin's defaults.</summary>
    public static ToneMapping Default { get; } = new("bt2390", 0, 100, 0, "auto");
}
