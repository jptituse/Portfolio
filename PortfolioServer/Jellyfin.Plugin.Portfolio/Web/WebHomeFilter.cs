using System.Collections;
using System.Reflection;
using Jellyfin.Plugin.Portfolio.Home;
using MediaBrowser.Controller.Net;
using MediaBrowser.Model.Querying;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Controllers;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.Extensions.Logging;

namespace Jellyfin.Plugin.Portfolio.Web;

/// <summary>
/// Titles Portfolio's rows for whoever asks for the web's Home: Home Screen Sections (HSS) gives each section one
/// title for everyone, as it was registered, so this changes the titles of Portfolio's in HSS's answer to its list of
/// sections (<c>GET /HomeScreen/Sections</c>), and starts the web's visit of the rows those titles are from
/// (<see cref="HomeRowsService.StartWebVisitAsync"/>). It knows HSS's action by its controller's and action's names
/// alone, as Jellyfin Enhanced's filter knows HSS's, so it needs nothing of HSS's to be built, and reads HSS's answer
/// by its properties' names.
/// </summary>
internal sealed class WebHomeFilter : IAsyncActionFilter
{
    private readonly HomeRowsService _rows;
    private readonly IAuthorizationContext _authorization;
    private readonly ILogger<WebHomeFilter> _logger;

    /// <summary>Initializes a new instance of the <see cref="WebHomeFilter"/> class.</summary>
    /// <param name="rows">Everyone's Home rows.</param>
    /// <param name="authorization">Says who is signed in.</param>
    /// <param name="logger">The log.</param>
    public WebHomeFilter(HomeRowsService rows, IAuthorizationContext authorization, ILogger<WebHomeFilter> logger)
    {
        _rows = rows;
        _authorization = authorization;
        _logger = logger;
    }

    /// <summary>Gets the admin's choices, which tests set.</summary>
    internal Func<WebHomeSettings> Settings { get; init; } = () => WebHomeSettings.Current;

    /// <inheritdoc/>
    public async Task OnActionExecutionAsync(ActionExecutingContext context, ActionExecutionDelegate next)
    {
        if (!IsSectionList(context.ActionDescriptor) || Settings() is not { IsOn: true } settings)
        {
            await next().ConfigureAwait(false);
            return;
        }

        var asked = context.ActionArguments.TryGetValue("userId", out var user) && user is Guid id ? id : (Guid?)null;
        var visit = context.ActionArguments.TryGetValue("pageHash", out var hash) && hash is Guid page ? page : (Guid?)null;
        var executed = await next().ConfigureAwait(false);
        if (executed.Exception is not null || executed.Result is not ObjectResult { Value: { } value } result || WebHomeSections.Slots(value).Count == 0)
        {
            return;
        }

        try
        {
            var signedIn = await _authorization.GetAuthorizationInfo(context.HttpContext).ConfigureAwait(false);
            if (signedIn.IsApiKey || signedIn.UserId == Guid.Empty || (asked is { } other && other != Guid.Empty && other != signedIn.UserId))
            {
                return;
            }

            var titles = await TitlesAsync(WebHome.Key(signedIn.UserId, _rows.HasSeerr, settings.ShowsSeerr), visit, context.HttpContext.RequestAborted).ConfigureAwait(false);
            result.Value = WebHomeSections.Retitled(value, titles) ?? value;
        }
        catch (Exception exception) when (exception is not OperationCanceledException || !context.HttpContext.RequestAborted.IsCancellationRequested)
        {
            _logger.LogWarning(exception, "Couldn't title Portfolio's rows on the web's Home");
        }
    }

    /// <summary>Whether an action is HSS's list of sections.</summary>
    /// <param name="action">The action.</param>
    /// <returns>Whether it is.</returns>
    internal static bool IsSectionList(Microsoft.AspNetCore.Mvc.Abstractions.ActionDescriptor action) =>
        action is ControllerActionDescriptor { ControllerName: "HomeScreen", ActionName: "GetHomeScreenSections" };

    /// <summary>The titles of the web visit's rows, by place; none if they aren't made within
    /// <see cref="WebHome.TitlesWait"/>, when the rows show untitled.</summary>
    private async Task<IReadOnlyDictionary<int, string>> TitlesAsync(HomeRowsKey key, Guid? visit, CancellationToken cancellationToken)
    {
        using var wait = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        wait.CancelAfter(WebHome.TitlesWait);
        try
        {
            var page = await _rows.StartWebVisitAsync(key, visit, WebHome.SlotCount, wait.Token).ConfigureAwait(false);
            return WebHome.Titles(page.Rows);
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            return new Dictionary<int, string>();
        }
    }
}

/// <summary>Home Screen Sections' list of sections (its <c>QueryResult</c> of its <c>HomeScreenSectionInfo</c>), read
/// and changed by its properties' names.</summary>
internal static class WebHomeSections
{
    private static readonly MethodInfo Clone =
        typeof(object).GetMethod("MemberwiseClone", BindingFlags.Instance | BindingFlags.NonPublic)!;

    /// <summary>The places of the rows of Portfolio's among the sections, in the list's order.</summary>
    /// <param name="value">HSS's answer.</param>
    /// <returns>The places, from 1.</returns>
    internal static IReadOnlyList<int> Slots(object value) =>
        Read(value) is { } list ? [.. list.Items.Select(item => WebHome.SlotOf(list.Section.GetValue(item) as string)).OfType<int>()] : [];

    /// <summary>
    /// The answer with each of Portfolio's sections titled by its row's title, the rest as they were; none if it has
    /// none of Portfolio's, or isn't an answer HSS gives. Nothing of HSS's is changed: the answer, its list and the
    /// sections changed are new, as HSS may keep its own.
    /// </summary>
    /// <param name="value">HSS's answer.</param>
    /// <param name="titles">The rows' titles by place; a place without one is untitled.</param>
    /// <returns>The new answer.</returns>
    internal static object? Retitled(object value, IReadOnlyDictionary<int, string> titles)
    {
        if (Read(value) is not { } list)
        {
            return null;
        }

        var items = (IList)Activator.CreateInstance(typeof(List<>).MakeGenericType(list.ElementType))!;
        var changed = false;
        foreach (var item in list.Items)
        {
            if (WebHome.SlotOf(list.Section.GetValue(item) as string) is { } slot)
            {
                var copy = Clone.Invoke(item, null)!;
                list.DisplayText.SetValue(copy, titles.GetValueOrDefault(slot, string.Empty));
                items.Add(copy);
                changed = true;
            }
            else
            {
                items.Add(item);
            }
        }

        if (!changed)
        {
            return null;
        }

        var constructor = value.GetType().GetConstructor([typeof(int?), typeof(int?), typeof(IReadOnlyList<>).MakeGenericType(list.ElementType)])
            ?? throw new InvalidOperationException("QueryResult has no constructor for its start, count and items");
        return constructor.Invoke([(int?)list.StartIndex, (int?)list.TotalRecordCount, items]);
    }

    private static SectionList? Read(object value)
    {
        var type = value.GetType();
        if (!type.IsGenericType || type.GetGenericTypeDefinition() != typeof(QueryResult<>))
        {
            return null;
        }

        var elementType = type.GetGenericArguments()[0];
        if (elementType.GetProperty("Section") is not { } section
            || section.PropertyType != typeof(string)
            || elementType.GetProperty("DisplayText") is not { CanWrite: true } displayText
            || displayText.PropertyType != typeof(string)
            || type.GetProperty("Items")?.GetValue(value) is not IEnumerable items)
        {
            return null;
        }

        return new SectionList(
            elementType,
            section,
            displayText,
            [.. items.Cast<object?>().OfType<object>()],
            type.GetProperty("StartIndex")?.GetValue(value) as int? ?? 0,
            type.GetProperty("TotalRecordCount")?.GetValue(value) as int? ?? 0);
    }

    private sealed record SectionList(Type ElementType, PropertyInfo Section, PropertyInfo DisplayText, IReadOnlyList<object> Items, int StartIndex, int TotalRecordCount);
}
