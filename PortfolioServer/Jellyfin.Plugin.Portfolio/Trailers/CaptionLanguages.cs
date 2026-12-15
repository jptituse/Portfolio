using MediaBrowser.Controller.Library;
using MediaBrowser.Model.Globalization;

namespace Jellyfin.Plugin.Portfolio.Trailers;

/// <summary>The languages the server's users see subtitles in, as their accounts on it have them.</summary>
/// <param name="userManager">The server's users.</param>
/// <param name="localization">The server's languages.</param>
public sealed class CaptionLanguages(IUserManager userManager, ILocalizationManager localization) : ICaptionLanguages
{
    /// <inheritdoc />
    public IReadOnlyList<string?> UserPreferences() =>
        userManager.GetUsers().Select(user => user.SubtitleLanguagePreference).ToList();

    /// <inheritdoc />
    public string? TwoLetterCode(string language) =>
        localization.FindLanguageInfo(language)?.TwoLetterISOLanguageName;
}
