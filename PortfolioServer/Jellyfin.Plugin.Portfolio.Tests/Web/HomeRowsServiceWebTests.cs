using Jellyfin.Plugin.Portfolio.Home;
using Jellyfin.Plugin.Portfolio.Tests.Home;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Web;

public class HomeRowsServiceWebTests
{
    private static readonly Guid User = Guid.NewGuid();

    [Fact]
    public async Task TheWebKeepsToTheRowsItsVisitStartedWith()
    {
        var library = MakeLibrary(latestCount: 3);
        using var service = Service(library);
        var visit = await service.StartWebVisitAsync(Key(), null, 20, CancellationToken.None);

        library.Libraries.RemoveAt(0);
        service.LibraryChanged();
        var app = await service.RowsAsync(Key(), 0, 10, CancellationToken.None);
        var web = await service.WebRowsAsync(Key(), 0, 20, CancellationToken.None);

        Assert.Equal(["Latest 1", "Latest 2", "Latest 3"], visit.Rows.Select(row => row.Name));
        Assert.Equal(["Latest 2", "Latest 3"], app.Rows.Select(row => row.Name));
        Assert.Equal(["Latest 1", "Latest 2", "Latest 3"], web.Rows.Select(row => row.Name));
    }

    [Fact]
    public async Task AVisitsNextPagesOfSectionsKeepToItAndANewVisitTakesTheNewestRows()
    {
        var library = MakeLibrary(latestCount: 2);
        using var service = Service(library);
        var visit = Guid.NewGuid();
        await service.StartWebVisitAsync(Key(), visit, 20, CancellationToken.None);

        library.Libraries.RemoveAt(0);
        service.LibraryChanged();
        var samePage = await service.StartWebVisitAsync(Key(), visit, 20, CancellationToken.None);
        var nextVisit = await service.StartWebVisitAsync(Key(), Guid.NewGuid(), 20, CancellationToken.None);

        Assert.Equal(["Latest 1", "Latest 2"], samePage.Rows.Select(row => row.Name));
        Assert.Equal(["Latest 2"], nextVisit.Rows.Select(row => row.Name));
        Assert.Equal(["Latest 2"], (await service.WebRowsAsync(Key(), 0, 20, CancellationToken.None)).Rows.Select(row => row.Name));
    }

    [Fact]
    public async Task AVisitWithoutAPageHashIsAVisitOfItsOwn()
    {
        var library = MakeLibrary(latestCount: 2);
        using var service = Service(library);
        await service.StartWebVisitAsync(Key(), null, 20, CancellationToken.None);

        library.Libraries.RemoveAt(0);
        service.LibraryChanged();
        var again = await service.StartWebVisitAsync(Key(), null, 20, CancellationToken.None);

        Assert.Equal(["Latest 2"], again.Rows.Select(row => row.Name));
    }

    [Fact]
    public async Task TheWebNeverChangesTheRowsTheAppsNextPagesComeFrom()
    {
        var library = MakeLibrary(latestCount: 3);
        using var service = Service(library);
        await service.RowsAsync(Key(), 0, 1, CancellationToken.None);

        library.Libraries.RemoveAt(1);
        service.LibraryChanged();
        var web = await service.StartWebVisitAsync(Key(), null, 20, CancellationToken.None);
        var appsSecond = await service.RowsAsync(Key(), 1, 1, CancellationToken.None);
        var appsNext = await service.RowsAsync(Key(), 0, 10, CancellationToken.None);

        Assert.Equal(["Latest 1", "Latest 3"], web.Rows.Select(row => row.Name));
        Assert.Equal(["Latest 2"], appsSecond.Rows.Select(row => row.Name));
        Assert.Equal(["Latest 1", "Latest 3"], appsNext.Rows.Select(row => row.Name));
        // The rows the web started were made once, and the app's new first page took them.
        Assert.Equal(2, library.Asks(nameof(IHomeLibrary.LatestLibrariesAsync)));
    }

    [Fact]
    public async Task TheWebStartsAVisitWhereItHasNone()
    {
        using var service = Service(MakeLibrary(latestCount: 2));

        var web = await service.WebRowsAsync(Key(), 1, 1, CancellationToken.None);

        Assert.Equal(["Latest 2"], web.Rows.Select(row => row.Name));
    }

    [Fact]
    public async Task GivesARowsItemsOnTheServerInTheRowsOrder()
    {
        var library = new FakeHomeLibrary();
        var view = new LibraryView(Guid.NewGuid(), "Movies", "movies");
        library.Libraries.Add(view);
        var movies = library.Visible([FakeHomeLibrary.Movie("Arrival"), FakeHomeLibrary.Movie("Dune"), FakeHomeLibrary.Movie("Heat")]);
        library.Latest[view.Id] = movies;
        using var service = Service(library);
        await service.StartWebVisitAsync(Key(), null, 20, CancellationToken.None);

        // One gone since can't be described, and is left out.
        library.Items.Remove(movies[1].Id);
        var items = await service.WebRowItemsAsync(Key(), 0, CancellationToken.None);

        Assert.Equal(["Arrival", "Heat"], items.Select(item => item.Name));
        Assert.Empty(await service.WebRowItemsAsync(Key(), 5, CancellationToken.None));
    }

    private static HomeRowsKey Key() => new(User, true, true);

    private static HomeRowsService Service(FakeHomeLibrary library) =>
        new(library, new FakeHomeSeerr(), (_, _) => Task.FromResult<int?>(7), () => true, new ManualTime(), NullLogger<HomeRowsService>.Instance);

    /// <summary>A library of <paramref name="latestCount"/> libraries, each with a movie of its own.</summary>
    internal static FakeHomeLibrary MakeLibrary(int latestCount)
    {
        var library = new FakeHomeLibrary();
        for (var number = 1; number <= latestCount; number++)
        {
            var view = new LibraryView(Guid.NewGuid(), $"Latest {number}", "movies");
            library.Libraries.Add(view);
            library.Latest[view.Id] = library.Visible([FakeHomeLibrary.Movie($"Movie {number}")]);
        }

        return library;
    }
}
