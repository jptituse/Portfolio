using Jellyfin.Database.Implementations.Entities;
using Jellyfin.Plugin.Portfolio.Home;
using Jellyfin.Plugin.Portfolio.Tests.Home;
using Jellyfin.Plugin.Portfolio.Tests.Seerr;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using Jellyfin.Plugin.Portfolio.Web;
using MediaBrowser.Model.Querying;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Abstractions;
using Microsoft.AspNetCore.Mvc.Controllers;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Web;

/// <summary>A section as Home Screen Sections lists it (its <c>HomeScreenSectionInfo</c>), by the properties the
/// filter reads.</summary>
public sealed class FakeSectionInfo
{
    public string? Section { get; set; }

    public string? DisplayText { get; set; }

    public int OrderIndex { get; set; }
}

public sealed class WebHomeFilterTests
{
    private readonly SignedIn _signedIn = new();

    public WebHomeFilterTests()
    {
        _signedIn.Info.User = new User("alexandra", "provider", "reset");
    }

    private Guid UserId => _signedIn.Info.User!.Id;

    // MARK: The list of sections

    [Fact]
    public void FindsItsRowsAmongTheSections()
    {
        var list = Sections("ContinueWatching", "PortfolioHomeRow02", "PortfolioHomeRow01", "PortfolioHomeRowX");

        Assert.Equal([2, 1], WebHomeSections.Slots(list));
        Assert.Empty(WebHomeSections.Slots(new QueryResult<string>(["PortfolioHomeRow01"])));
        Assert.Empty(WebHomeSections.Slots(new object()));
    }

    [Fact]
    public void TitlesItsRowsInANewAnswerLeavingHomeScreenSectionsOwnAsTheyWere()
    {
        var list = Sections("ContinueWatching", "PortfolioHomeRow01", "PortfolioHomeRow02");

        var titled = Assert.IsType<QueryResult<FakeSectionInfo>>(WebHomeSections.Retitled(list, new Dictionary<int, string> { [1] = "Your Favorites" }));

        Assert.Equal(["Continue Watching", "Your Favorites", string.Empty], titled.Items.Select(item => item.DisplayText));
        Assert.Equal([0, 1, 2], titled.Items.Select(item => item.OrderIndex));
        Assert.Equal(3, titled.TotalRecordCount);
        Assert.Same(list.Items[0], titled.Items[0]);
        Assert.Equal(["Continue Watching", "Portfolio: Home row 1", "Portfolio: Home row 2"], list.Items.Select(item => item.DisplayText));
    }

    [Fact]
    public void ChangesNothingWithoutItsRows()
    {
        Assert.Null(WebHomeSections.Retitled(Sections("ContinueWatching"), new Dictionary<int, string>()));
        Assert.Null(WebHomeSections.Retitled(new QueryResult<string>(["a"]), new Dictionary<int, string>()));
    }

    // MARK: The filter

    [Fact]
    public async Task TitlesTheRowsForWhoeverAsks()
    {
        using var rows = Service(HomeRowsServiceWebTests.MakeLibrary(latestCount: 2));
        var filter = Filter(rows, isOn: true);

        var result = await RunAsync(filter, Sections("ContinueWatching", "PortfolioHomeRow01", "PortfolioHomeRow02", "PortfolioHomeRow03"), UserId);

        Assert.Equal(["Continue Watching", "Latest Latest 1", "Latest Latest 2", string.Empty], Titles(result));
        // The rows' content comes from the rows the titles did.
        Assert.Equal(["Latest 1", "Latest 2"], (await rows.WebRowsAsync(WebHome.Key(UserId, true, true), 0, 20, CancellationToken.None)).Rows.Select(row => row.Name));
    }

    [Fact]
    public async Task LeavesTheSectionsAsTheyAreWhileTheRowsArentShown()
    {
        using var rows = Service(HomeRowsServiceWebTests.MakeLibrary(latestCount: 1));

        var result = await RunAsync(Filter(rows, isOn: false), Sections("PortfolioHomeRow01"), UserId);

        Assert.Equal(["Portfolio: Home row 1"], Titles(result));
    }

    [Fact]
    public async Task LeavesTheSectionsOfSomeoneElseAsTheyAre()
    {
        using var rows = Service(HomeRowsServiceWebTests.MakeLibrary(latestCount: 1));

        var result = await RunAsync(Filter(rows, isOn: true), Sections("PortfolioHomeRow01"), Guid.NewGuid());

        Assert.Equal(["Portfolio: Home row 1"], Titles(result));
    }

    [Fact]
    public async Task LeavesEveryOtherActionAlone()
    {
        using var rows = Service(HomeRowsServiceWebTests.MakeLibrary(latestCount: 1));

        var result = await RunAsync(Filter(rows, isOn: true), Sections("PortfolioHomeRow01"), UserId, action: "GetSectionContent");

        Assert.Equal(["Portfolio: Home row 1"], Titles(result));
    }

    private static QueryResult<FakeSectionInfo> Sections(params string[] ids) => new(
        0,
        ids.Length,
        [
            .. ids.Select((id, index) => new FakeSectionInfo
            {
                Section = id,
                DisplayText = WebHome.SlotOf(id) is { } slot ? WebHome.SectionName(slot) : "Continue Watching",
                OrderIndex = index,
            }),
        ]);

    private static IEnumerable<string?> Titles(object? result) =>
        Assert.IsType<QueryResult<FakeSectionInfo>>(Assert.IsType<ObjectResult>(result).Value).Items.Select(item => item.DisplayText);

    private static async Task<IActionResult?> RunAsync(WebHomeFilter filter, object sections, Guid userId, string action = "GetHomeScreenSections")
    {
        var context = new ActionContext(
            new DefaultHttpContext(),
            new RouteData(),
            new ControllerActionDescriptor { ControllerName = "HomeScreen", ActionName = action },
            new Microsoft.AspNetCore.Mvc.ModelBinding.ModelStateDictionary());
        var executing = new ActionExecutingContext(context, [], new Dictionary<string, object?> { ["userId"] = userId, ["pageHash"] = Guid.NewGuid() }, new object());
        var executed = new ActionExecutedContext(context, [], new object()) { Result = new ObjectResult(sections) };
        await filter.OnActionExecutionAsync(executing, () => Task.FromResult(executed));
        return executed.Result;
    }

    private WebHomeFilter Filter(HomeRowsService rows, bool isOn) =>
        new(rows, _signedIn, NullLogger<WebHomeFilter>.Instance) { Settings = () => new WebHomeSettings(isOn, true) };

    private static HomeRowsService Service(FakeHomeLibrary library) =>
        new(library, new FakeHomeSeerr(), (_, _) => Task.FromResult<int?>(7), () => true, new ManualTime(), NullLogger<HomeRowsService>.Instance);
}
