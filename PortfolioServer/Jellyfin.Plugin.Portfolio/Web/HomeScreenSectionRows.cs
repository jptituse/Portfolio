using MediaBrowser.Model.Dto;
using MediaBrowser.Model.Querying;

namespace Jellyfin.Plugin.Portfolio.Web;

/// <summary>What Home Screen Sections hands a section's content's method: who asks, as it has checked, and the
/// section's additional data, Portfolio's row's place.</summary>
public sealed class HomeScreenSectionRequest
{
    /// <summary>Gets or sets who asks.</summary>
    public Guid UserId { get; set; }

    /// <summary>Gets or sets the section's additional data.</summary>
    public string? AdditionalData { get; set; }
}

/// <summary>
/// The content of Portfolio's rows' sections, for Home Screen Sections, which finds this class by name and makes one
/// for each ask, from its own services (<see cref="HomeScreenSections.SectionPayload"/>). It takes none of the
/// plugin's: whether those are the server's own is HSS's to say, so it reads the rows the plugin made
/// (<see cref="WebHome.Rows"/>).
/// </summary>
public sealed class HomeScreenSectionRows
{
    /// <summary>The server's items in a row of Portfolio's, in order.</summary>
    /// <param name="request">Who, and which row.</param>
    /// <returns>The items.</returns>
    public QueryResult<BaseItemDto> GetResults(HomeScreenSectionRequest request) =>
        WebHome.Results(WebHome.Rows, WebHomeSettings.Current, request.UserId, request.AdditionalData, WebHome.Logger);
}

/// <summary>What File Transformation hands a change to a file: the file as it is.</summary>
public sealed class IndexHtmlFile
{
    /// <summary>Gets or sets the file as it is.</summary>
    public string? Contents { get; set; }
}

/// <summary>Puts Portfolio's script in the web client's page, for File Transformation, which finds this class by name
/// (<see cref="HomeScreenSections.ScriptPayload"/>).</summary>
public static class WebHomeScript
{
    /// <summary>The web client's page with Portfolio's script in it.</summary>
    /// <param name="file">The page as it is.</param>
    /// <returns>The page with the script.</returns>
    public static string IndexHtml(IndexHtmlFile file) =>
        WebHome.WithScript(file.Contents ?? string.Empty, WebHome.BasePath, Plugin.Instance?.Version.ToString() ?? "0");
}
