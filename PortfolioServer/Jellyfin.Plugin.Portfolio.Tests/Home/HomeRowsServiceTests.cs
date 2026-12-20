using System.Text.Json;
using Jellyfin.Plugin.Portfolio.Api;
using Jellyfin.Plugin.Portfolio.Home;
using Jellyfin.Plugin.Portfolio.Tests.Trailers;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Controller.Entities.Audio;
using MediaBrowser.Controller.Entities.Movies;
using MediaBrowser.Controller.Entities.TV;
using MediaBrowser.Model.Entities;
using Microsoft.Extensions.Logging.Abstractions;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

public class HomeRowsServiceTests
{
    private static readonly Guid User = Guid.NewGuid();

    // MARK: Pages

    [Fact]
    public async Task GivesTheRowsAfterContinueWatchingAPageAtATime()
    {
        var (library, _) = MakeLibrary(latestCount: 3);
        library.Resume.Add(FakeHomeLibrary.Movie("Arrival"));
        using var service = Service(library);

        var first = await service.RowsAsync(Key(), 0, 2, CancellationToken.None);
        var second = await service.RowsAsync(Key(), 2, 2, CancellationToken.None);

        Assert.Equal(["Latest 1", "Latest 2"], first.Rows.Select(row => row.Name));
        Assert.True(first.HasMore);
        Assert.Equal(["Latest 3"], second.Rows.Select(row => row.Name));
        Assert.False(second.HasMore);
        Assert.DoesNotContain(first.Rows, row => row.Id == HomeRowMaker.ContinueWatchingId);
    }

    [Fact]
    public async Task KeepsTheRowsUntilTheyreStale()
    {
        var (library, _) = MakeLibrary(latestCount: 2);
        using var service = Service(library);

        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);
        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);

        Assert.Equal(1, library.Asks(nameof(IHomeLibrary.LatestLibrariesAsync)));
    }

    [Fact]
    public async Task KeepsEachPersonsRowsAndEachWayApart()
    {
        var (library, _) = MakeLibrary(latestCount: 1);
        using var service = Service(library);

        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);
        await service.RowsAsync(Key() with { UsesSeerr = false }, 0, 10, CancellationToken.None);
        await service.RowsAsync(Key() with { User = Guid.NewGuid() }, 0, 10, CancellationToken.None);

        Assert.Equal(3, library.Asks(nameof(IHomeLibrary.LatestLibrariesAsync)));
    }

    // MARK: Making them again

    [Fact]
    public async Task MakesThemAgainOnceWhatTheyWatchedChanges()
    {
        var (library, _) = MakeLibrary(latestCount: 1);
        using var service = Service(library);
        Assert.DoesNotContain((await service.RowsAsync(Key(), 0, 10, CancellationToken.None)).Rows, row => row.Kind == HomeRowKind.Favorites);

        library.Favorites = [FakeHomeLibrary.Movie("Dune")];
        // Someone else's watching changes nothing of theirs.
        service.Watched(Guid.NewGuid());
        Assert.DoesNotContain((await service.RowsAsync(Key(), 0, 10, CancellationToken.None)).Rows, row => row.Kind == HomeRowKind.Favorites);
        service.Watched(User);

        Assert.Contains((await service.RowsAsync(Key(), 0, 10, CancellationToken.None)).Rows, row => row.Kind == HomeRowKind.Favorites);
    }

    [Fact]
    public async Task GoesOnFromTheRowsTheFirstPageCameFrom()
    {
        var (library, _) = MakeLibrary(latestCount: 3);
        using var service = Service(library);
        await service.RowsAsync(Key(), 0, 1, CancellationToken.None);

        library.Libraries.RemoveAt(1);
        service.LibraryChanged();
        var second = await service.RowsAsync(Key(), 1, 1, CancellationToken.None);
        var again = await service.RowsAsync(Key(), 0, 10, CancellationToken.None);

        Assert.Equal(["Latest 2"], second.Rows.Select(row => row.Name));
        Assert.Equal(["Latest 1", "Latest 3"], again.Rows.Select(row => row.Name));
    }

    [Fact]
    public async Task MakesThemAgainADayLater()
    {
        var (library, _) = MakeLibrary(latestCount: 1);
        var time = new ManualTime();
        using var service = Service(library, time);
        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);

        time.Advance(TimeSpan.FromHours(23));
        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);
        Assert.Equal(1, library.Asks(nameof(IHomeLibrary.LatestLibrariesAsync)));

        time.Advance(TimeSpan.FromHours(1));
        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);
        Assert.Equal(2, library.Asks(nameof(IHomeLibrary.LatestLibrariesAsync)));
    }

    [Fact]
    public async Task MakesThemAgainSoonerWhereSomethingCouldntBeAsked()
    {
        var (library, _) = MakeLibrary(latestCount: 1);
        library.FailsRecommendations = true;
        var time = new ManualTime();
        using var service = Service(library, time);
        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);

        time.Advance(HomeRowsService.IncompleteAge);
        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);

        Assert.Equal(2, library.Asks(nameof(IHomeLibrary.LatestLibrariesAsync)));
    }

    [Fact]
    public async Task MakesEveryonesRowsAgainAsTheDailyTaskDoes()
    {
        var (library, _) = MakeLibrary(latestCount: 1);
        using var service = Service(library);
        await service.RowsAsync(Key(), 0, 10, CancellationToken.None);
        await service.RowsAsync(Key() with { User = Guid.NewGuid() }, 0, 10, CancellationToken.None);

        var task = new RefreshHomeRowsTask(service);
        await task.ExecuteAsync(new RecordedProgress(), CancellationToken.None);

        Assert.Equal(4, library.Asks(nameof(IHomeLibrary.LatestLibrariesAsync)));
        Assert.Contains(task.GetDefaultTriggers(), trigger => trigger.TimeOfDayTicks == TimeSpan.FromHours(5).Ticks);
    }

    // MARK: What the app reads

    [Fact]
    public async Task AnswersWithTheServersDescriptionsAndSeerrsOwn()
    {
        var library = new FakeHomeLibrary();
        var dune = library.Visible([FakeHomeLibrary.Movie("Dune")])[0];
        var seerr = new FakeHomeSeerr
        {
            TopMovies = [new HomeTitle { Id = dune.Id.ToString("N") }, FakeHomeSeerr.Movie(1, "Wicked")],
        };
        using var service = Service(library, seerr: seerr);

        var answer = await service.AnswerAsync(Key(), 0, 10, CancellationToken.None);

        var row = answer.Rows.Single(row => row.Id == "top-movies");
        Assert.Equal("TopMovies", row.Kind);
        Assert.Equal("Dune", row.Items[0].Item?.Name);
        Assert.Equal("Movie", row.Items[1].SeerrKind);
        Assert.Equal("Wicked", JsonDocument.Parse(row.Items[1].Seerr!).RootElement.GetProperty("title").GetString());
    }

    [Fact]
    public async Task AnswersACollectionsRowWithItsCollection()
    {
        var library = new FakeHomeLibrary();
        var space = library.Visible([new LibraryItem { Id = Guid.NewGuid(), Name = "Space", Kind = LibraryItemKind.BoxSet }])[0];
        library.Collections.Add(space);
        var movies = library.Visible(Enumerable.Range(1, 3).Select(number => FakeHomeLibrary.Movie($"Space {number}")));
        // One removed since, which the server no longer describes.
        library.CollectionItems[space.Id] = [.. movies, FakeHomeLibrary.Movie("Gone")];
        using var service = Service(library);

        var answer = await service.AnswerAsync(Key(), 0, 10, CancellationToken.None);

        var row = Assert.Single(answer.Rows);
        Assert.Equal("Collection", row.Kind);
        Assert.Equal("Space", row.Collection?.Name);
        Assert.Equal(["Space 1", "Space 2", "Space 3"], row.Items.Select(item => item.Item?.Name));
    }

    [Fact]
    public void SaysTheServerMakesHomeRowsWhileTheAdminHasItOn()
    {
        Assert.Contains("HomeRows", PortfolioController.Features(streamsTrailers: false, hasSeerr: false, makesHomeRows: true));
        Assert.DoesNotContain("HomeRows", PortfolioController.Features(streamsTrailers: true, hasSeerr: true, makesHomeRows: false));
    }

    // MARK: What makes them again

    [Fact]
    public void MakesThemAgainForWhatHomeShows()
    {
        Assert.True(HomeRowsEvents.Matters(new Movie()));
        Assert.True(HomeRowsEvents.Matters(new Series()));
        Assert.True(HomeRowsEvents.Matters(new Episode()));
        Assert.True(HomeRowsEvents.Matters(new BoxSet()));
        Assert.False(HomeRowsEvents.Matters(new Audio()));
        Assert.False(HomeRowsEvents.Matters((BaseItem?)null));
    }

    [Fact]
    public void MakesThemAgainForWhatsWatchedButNotAsItPlays()
    {
        Assert.True(HomeRowsEvents.Matters(UserDataSaveReason.PlaybackFinished));
        Assert.True(HomeRowsEvents.Matters(UserDataSaveReason.TogglePlayed));
        Assert.True(HomeRowsEvents.Matters(UserDataSaveReason.UpdateUserRating));
        Assert.False(HomeRowsEvents.Matters(UserDataSaveReason.PlaybackProgress));
    }

    // MARK: Helpers

    private static HomeRowsKey Key() => new(User, true, true);

    private static HomeRowsService Service(FakeHomeLibrary library, TimeProvider? time = null, FakeHomeSeerr? seerr = null) =>
        new(library, seerr ?? new FakeHomeSeerr(), (_, _) => Task.FromResult<int?>(7), () => true, time ?? new ManualTime(), NullLogger<HomeRowsService>.Instance);

    /// <summary>A library of <paramref name="latestCount"/> libraries, each with a movie of its own, so their Latest rows
    /// share nothing.</summary>
    private static (FakeHomeLibrary Library, List<LibraryView> Libraries) MakeLibrary(int latestCount)
    {
        var library = new FakeHomeLibrary();
        for (var number = 1; number <= latestCount; number++)
        {
            var view = new LibraryView(Guid.NewGuid(), $"Latest {number}", "movies");
            library.Libraries.Add(view);
            library.Latest[view.Id] = library.Visible([FakeHomeLibrary.Movie($"Movie {number}")]);
        }

        return (library, [.. library.Libraries]);
    }
}
