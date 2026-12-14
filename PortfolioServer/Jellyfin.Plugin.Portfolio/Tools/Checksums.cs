using System.Security.Cryptography;

namespace Jellyfin.Plugin.Portfolio.Tools;

/// <summary>SHA-256 checksums, as yt-dlp and Deno publish them beside their releases.</summary>
internal static class Checksums
{
    /// <summary>
    /// The checksum a file of checksums gives a file, in lowercase: lines of a checksum and a file name, as
    /// sha256sum writes them (yt-dlp's <c>SHA2-256SUMS</c>, Deno's <c>.sha256sum</c> files).
    /// </summary>
    /// <param name="sums">The file of checksums.</param>
    /// <param name="fileName">The file whose checksum it gives.</param>
    /// <returns>Its checksum, else null.</returns>
    public static string? Find(string sums, string fileName)
    {
        foreach (var line in sums.Split('\n'))
        {
            var parts = line.Trim().Split(' ', 2, StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
            // sha256sum marks a file read as binary with an asterisk before its name.
            if (parts.Length == 2 && parts[1].TrimStart('*') == fileName && IsChecksum(parts[0]))
            {
                return parts[0].ToLowerInvariant();
            }
        }

        return null;
    }

    /// <summary>A file's SHA-256 checksum, in lowercase.</summary>
    /// <param name="path">The file.</param>
    /// <param name="cancellationToken">Stops reading it.</param>
    /// <returns>Its checksum.</returns>
    public static async Task<string> OfFileAsync(string path, CancellationToken cancellationToken)
    {
        await using var stream = File.OpenRead(path);
        var hash = await SHA256.HashDataAsync(stream, cancellationToken).ConfigureAwait(false);
        return Convert.ToHexStringLower(hash);
    }

    private static bool IsChecksum(string text) => text.Length == 64 && text.All(Uri.IsHexDigit);
}
