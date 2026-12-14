using System.Runtime.InteropServices;

namespace Jellyfin.Plugin.Portfolio.Tools;

/// <summary>The operating systems the server can run on, as far as the tools care.</summary>
public enum ServerOS
{
    /// <summary>Linux with glibc, as Jellyfin's own packages and Docker images are.</summary>
    Linux,

    /// <summary>macOS.</summary>
    MacOS,

    /// <summary>Windows.</summary>
    Windows,
}

/// <summary>
/// Which of yt-dlp's and Deno's release builds run on the server: yt-dlp's standalone builds, which need
/// no Python, and Deno's, by its target names.
/// </summary>
/// <param name="YtDlpAsset">yt-dlp's release file for the server.</param>
/// <param name="DenoTarget">Deno's target, the middle of its release files' names.</param>
/// <param name="IsWindows">Whether the server runs Windows, where the tools end in .exe.</param>
public sealed record ToolPlatform(string YtDlpAsset, string DenoTarget, bool IsWindows)
{
    /// <summary>Gets yt-dlp's file name, once installed.</summary>
    public string YtDlpFileName => IsWindows ? "yt-dlp.exe" : "yt-dlp";

    /// <summary>Gets Deno's file name, in its zip and once installed.</summary>
    public string DenoFileName => IsWindows ? "deno.exe" : "deno";

    /// <summary>Gets the tools for the server this runs on, else null where they have no build for it.</summary>
    public static ToolPlatform? Current
    {
        get
        {
            ServerOS? os = OperatingSystem.IsLinux() ? ServerOS.Linux
                : OperatingSystem.IsMacOS() ? ServerOS.MacOS
                : OperatingSystem.IsWindows() ? ServerOS.Windows
                : null;
            return os is { } known ? For(known, RuntimeInformation.OSArchitecture) : null;
        }
    }

    /// <summary>
    /// The tools for a server, else null where yt-dlp or Deno has no build for it (such as Windows on Arm,
    /// or musl's Linux, which Deno doesn't build for), whose admin sets their paths instead.
    /// </summary>
    /// <param name="os">The server's operating system.</param>
    /// <param name="architecture">The server's processor.</param>
    /// <returns>The tools, else null.</returns>
    public static ToolPlatform? For(ServerOS os, Architecture architecture) => (os, architecture) switch
    {
        (ServerOS.Linux, Architecture.X64) => new("yt-dlp_linux", "x86_64-unknown-linux-gnu", false),
        (ServerOS.Linux, Architecture.Arm64) => new("yt-dlp_linux_aarch64", "aarch64-unknown-linux-gnu", false),
        // yt-dlp's macOS build is universal.
        (ServerOS.MacOS, Architecture.X64) => new("yt-dlp_macos", "x86_64-apple-darwin", false),
        (ServerOS.MacOS, Architecture.Arm64) => new("yt-dlp_macos", "aarch64-apple-darwin", false),
        (ServerOS.Windows, Architecture.X64) => new("yt-dlp.exe", "x86_64-pc-windows-msvc", true),
        _ => null,
    };
}
