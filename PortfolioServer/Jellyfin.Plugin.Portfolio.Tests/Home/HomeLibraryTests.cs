using Jellyfin.Data.Enums;
using Jellyfin.Plugin.Portfolio.Home;
using MediaBrowser.Controller.Dto;
using MediaBrowser.Controller.Entities;
using MediaBrowser.Model.Dto;
using MediaBrowser.Model.Entities;
using MediaBrowser.Model.Querying;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

public class HomeLibraryTests
{
    private static readonly Guid Show = Guid.Parse("11111111-1111-1111-1111-111111111111");
    private static readonly Guid OtherShow = Guid.Parse("22222222-2222-2222-2222-222222222222");

    [Theory]
    [InlineData(RecommendationType.SimilarToRecentlyPlayed, HomeRowReason.Watched)]
    [InlineData(RecommendationType.SimilarToLikedItem, HomeRowReason.Liked)]
    [InlineData(RecommendationType.HasDirectorFromRecentlyPlayed, HomeRowReason.DirectedBy)]
    [InlineData(RecommendationType.HasLikedDirector, HomeRowReason.DirectedBy)]
    [InlineData(RecommendationType.HasActorFromRecentlyPlayed, HomeRowReason.Starring)]
    [InlineData(RecommendationType.HasLikedActor, HomeRowReason.Starring)]
    public void ReadsEachKindOfRecommendationAsTheAppDoes(RecommendationType type, HomeRowReason reason)
    {
        Assert.Equal(reason, HomeLibrary.ReasonOf(type));
    }

    [Theory]
    [InlineData(PersonKind.Actor, nameof(LibraryCreditKind.Actor))]
    [InlineData(PersonKind.Director, nameof(LibraryCreditKind.Director))]
    [InlineData(PersonKind.Writer, nameof(LibraryCreditKind.Writer))]
    [InlineData(PersonKind.Producer, nameof(LibraryCreditKind.Producer))]
    [InlineData(PersonKind.GuestStar, nameof(LibraryCreditKind.GuestStar))]
    [InlineData(PersonKind.Composer, nameof(LibraryCreditKind.Other))]
    [InlineData(PersonKind.Creator, nameof(LibraryCreditKind.Other))]
    [InlineData(PersonKind.Unknown, nameof(LibraryCreditKind.Other))]
    public void ReadsEachKindOfCredit(PersonKind kind, string credit)
    {
        Assert.Equal(Enum.Parse<LibraryCreditKind>(credit), HomeLibrary.CreditKindOf(kind));
    }

    [Theory]
    [InlineData(nameof(LibraryCreditKind.Director), "Director")]
    [InlineData(nameof(LibraryCreditKind.Actor), "Actor")]
    [InlineData(nameof(LibraryCreditKind.GuestStar), "Actor")]
    [InlineData(nameof(LibraryCreditKind.Writer), "Actor")]
    [InlineData(nameof(LibraryCreditKind.Other), "Actor")]
    public void AsksForADirectorsCreditsElseAnActors(string kind, string personType)
    {
        Assert.Equal([personType], HomeLibrary.PersonTypesFor(Enum.Parse<LibraryCreditKind>(kind)));
    }

    [Fact]
    public void ReadsTheTMDbIDWhateverTheCaseOfItsKey()
    {
        Assert.Equal(603, HomeLibrary.TmdbIdOf(new Dictionary<string, string> { ["Imdb"] = "tt0133093", ["tmdb"] = "603" }));
        Assert.Equal(603, HomeLibrary.TmdbIdOf(new Dictionary<string, string> { ["Tmdb"] = "603" }));
    }

    [Theory]
    [InlineData("abc")]
    [InlineData(" 603")]
    [InlineData("")]
    public void ReadsNoTMDbIDThatIsntAWholeNumber(string value)
    {
        Assert.Null(HomeLibrary.TmdbIdOf(new Dictionary<string, string> { ["Tmdb"] = value }));
    }

    [Fact]
    public void ReadsNoTMDbIDWithoutOne()
    {
        Assert.Null(HomeLibrary.TmdbIdOf(new Dictionary<string, string> { ["Imdb"] = "tt0133093" }));
        Assert.Null(HomeLibrary.TmdbIdOf(null));
    }

    [Theory]
    [InlineData(BaseItemKind.Movie, nameof(LibraryItemKind.Movie))]
    [InlineData(BaseItemKind.Series, nameof(LibraryItemKind.Series))]
    [InlineData(BaseItemKind.Season, nameof(LibraryItemKind.Season))]
    [InlineData(BaseItemKind.Episode, nameof(LibraryItemKind.Episode))]
    [InlineData(BaseItemKind.BoxSet, nameof(LibraryItemKind.BoxSet))]
    [InlineData(BaseItemKind.MusicVideo, nameof(LibraryItemKind.MusicVideo))]
    [InlineData(BaseItemKind.Trailer, nameof(LibraryItemKind.Other))]
    [InlineData(BaseItemKind.Folder, nameof(LibraryItemKind.Other))]
    public void ReadsEachKindOfItem(BaseItemKind kind, string item)
    {
        Assert.Equal(Enum.Parse<LibraryItemKind>(item), HomeLibrary.KindOf(kind));
    }

    [Fact]
    public void NamesCollectionTypesAsJellyfinDoesAndNoneAsMixed()
    {
        Assert.Equal("movies", HomeLibrary.CollectionTypeName(CollectionType.movies));
        Assert.Equal("tvshows", HomeLibrary.CollectionTypeName(CollectionType.tvshows));
        Assert.Equal("boxsets", HomeLibrary.CollectionTypeName(CollectionType.boxsets));
        Assert.Equal("livetv", HomeLibrary.CollectionTypeName(CollectionType.livetv));
        Assert.Equal("mixed", HomeLibrary.CollectionTypeName(null));
    }

    [Fact]
    public void KeepsTheLibrariesWithLatestRowsInTheirOrder()
    {
        var movies = new LibraryView(Guid.NewGuid(), "Movies", "movies");
        var leftOut = new LibraryView(Guid.NewGuid(), "4K Movies", "movies");
        var collections = new LibraryView(Guid.NewGuid(), "Collections", "boxsets");
        var shows = new LibraryView(Guid.NewGuid(), "Shows", "tvshows");
        var playlists = new LibraryView(Guid.NewGuid(), "Playlists", "playlists");
        var liveTv = new LibraryView(Guid.NewGuid(), "Live TV", "livetv");
        var mixed = new LibraryView(Guid.NewGuid(), "Everything", "mixed");
        var music = new LibraryView(Guid.NewGuid(), "Music", "music");

        var kept = HomeLibrary.LibrariesWithLatestRows([movies, leftOut, collections, shows, playlists, liveTv, mixed, music], [leftOut.Id]);

        Assert.Equal([movies, shows, mixed, music], kept);
    }

    [Fact]
    public void ListsALatestGroupAsItsParentOnlyWithSeveralInIt()
    {
        var parent = new Listed("Season 2");
        var first = new Listed("Episode 1");
        var second = new Listed("Episode 2");

        Assert.Same(parent, HomeLibrary.ListedOf(parent, [first, second], _ => false));
        Assert.Same(first, HomeLibrary.ListedOf(parent, [first], _ => false));
        Assert.Same(first, HomeLibrary.ListedOf(null, [first, second], _ => false));
    }

    [Fact]
    public void ListsAMusicAlbumForOneTrack()
    {
        var album = new Listed("Album");
        var track = new Listed("Track");

        Assert.Same(album, HomeLibrary.ListedOf(album, [track], item => item == album));
    }

    [Fact]
    public void FindsTheShowsOfSeasonsAndEpisodesOnceInOrder()
    {
        LibraryItem[] listed =
        [
            Item("Movie", LibraryItemKind.Movie),
            Item("Episode", LibraryItemKind.Episode, OtherShow),
            Item("Season", LibraryItemKind.Season, Show),
            Item("Another episode", LibraryItemKind.Episode, OtherShow),
            Item("Orphan", LibraryItemKind.Episode),
        ];

        Assert.Equal([OtherShow, Show], HomeLibrary.ShowsToFind(listed));
    }

    [Fact]
    public void ListsAShowOnceInThePlaceOfItsSeasonsAndEpisodes()
    {
        var added = new DateTimeOffset(2026, 12, 1, 0, 0, 0, TimeSpan.Zero);
        var movie = Item("Movie", LibraryItemKind.Movie);
        var episode = Item("Episode", LibraryItemKind.Episode, Show) with { DateCreated = added };
        var anotherEpisode = Item("Another episode", LibraryItemKind.Episode, Show);
        var show = Item("Show", LibraryItemKind.Series, id: Show);

        var items = HomeLibrary.ShowsInPlaceOfSeasonsAndEpisodes([movie, episode, anotherEpisode], new Dictionary<Guid, LibraryItem> { [Show] = show });

        Assert.Equal([movie.Id, Show], items.Select(item => item.Id));
        Assert.Equal(added, items[1].DateLastMediaAdded);
        Assert.False(items[1].HasNewSeason);
    }

    [Fact]
    public void DatesAShowInASeasonsPlaceByItsNewestEpisodeAndMarksItsNewSeason()
    {
        var newest = new DateTimeOffset(2026, 12, 2, 0, 0, 0, TimeSpan.Zero);
        var season = Item("Season", LibraryItemKind.Season, Show) with { DateCreated = newest.AddDays(-30), DateLastMediaAdded = newest };
        var show = Item("Show", LibraryItemKind.Series, id: Show) with { DateLastMediaAdded = newest.AddDays(-60) };

        var items = HomeLibrary.ShowsInPlaceOfSeasonsAndEpisodes([season], new Dictionary<Guid, LibraryItem> { [Show] = show });

        Assert.Equal(Show, Assert.Single(items).Id);
        Assert.Equal(newest, items[0].DateLastMediaAdded);
        Assert.True(items[0].HasNewSeason);
        Assert.True(items[0].Title.HasNewSeason);
    }

    [Fact]
    public void KeepsASeasonOrEpisodeWhoseShowIsntFound()
    {
        var episode = Item("Episode", LibraryItemKind.Episode, Show);
        var orphan = Item("Orphan", LibraryItemKind.Episode);

        var items = HomeLibrary.ShowsInPlaceOfSeasonsAndEpisodes([episode, orphan, episode], new Dictionary<Guid, LibraryItem>());

        Assert.Equal([episode, orphan], items);
    }

    [Fact]
    public void DoesntListAShowAgainForItsEpisode()
    {
        var show = Item("Show", LibraryItemKind.Series, id: Show);
        var episode = Item("Episode", LibraryItemKind.Episode, Show);

        var items = HomeLibrary.ShowsInPlaceOfSeasonsAndEpisodes([show, episode], new Dictionary<Guid, LibraryItem> { [Show] = show });

        Assert.Equal([show], items);
    }

    [Fact]
    public void PutsPeopleInTheirPlacesThenActorsFirst()
    {
        PersonInfo[] people =
        [
            Person("Writer", PersonKind.Writer, null),
            Person("Director", PersonKind.Director, null),
            Person("Second", PersonKind.Actor, 1),
            Person("Composer", PersonKind.Composer, null),
            Person("Producer", PersonKind.Producer, null),
            Person("Lead", PersonKind.Actor, 0),
            Person("Guest", PersonKind.GuestStar, null),
            Person("Uncredited", PersonKind.Actor, null),
            Person("Editor", PersonKind.Editor, null),
        ];

        var order = HomeLibrary.PeopleInOrder(people).Select(person => person.Name);

        Assert.Equal(["Lead", "Second", "Uncredited", "Guest", "Director", "Writer", "Composer", "Producer", "Editor"], order);
    }

    [Fact]
    public void ReadsTheLanguageOfTheDefaultAudioTrack()
    {
        MediaStream[] streams =
        [
            new() { Type = MediaStreamType.Video, Language = "jpn", IsDefault = true },
            new() { Type = MediaStreamType.Audio, Language = "eng" },
            new() { Type = MediaStreamType.Audio, Language = "jpn", IsDefault = true },
            new() { Type = MediaStreamType.Subtitle, Language = "fre", IsDefault = true },
        ];

        Assert.Equal("jpn", HomeLibrary.AudioLanguageOf(streams));
    }

    [Fact]
    public void ReadsTheLanguageOfTheFirstAudioTrackWithoutADefault()
    {
        MediaStream[] streams =
        [
            new() { Type = MediaStreamType.Video },
            new() { Type = MediaStreamType.Audio, Language = "ENG" },
            new() { Type = MediaStreamType.Audio, Language = "jpn" },
        ];

        Assert.Equal("ENG", HomeLibrary.AudioLanguageOf(streams));
    }

    [Fact]
    public void ReadsNoLanguageWhereTheDefaultAudioTrackNamesNone()
    {
        MediaStream[] streams =
        [
            new() { Type = MediaStreamType.Audio, IsDefault = true },
            new() { Type = MediaStreamType.Audio, Language = "eng" },
        ];

        Assert.Null(HomeLibrary.AudioLanguageOf(streams));
        Assert.Null(HomeLibrary.AudioLanguageOf([new MediaStream { Type = MediaStreamType.Video, Language = "eng" }]));
    }

    [Fact]
    public void ListsGenresWithNamesWithTheirIdentifiers()
    {
        var drama = Guid.NewGuid();

        var genres = HomeLibrary.GenreItemsOf(["Drama", "", "Drama"], _ => drama);

        Assert.Equal([new LibraryGenre(drama, "Drama"), new LibraryGenre(drama, "Drama")], genres);
        Assert.Empty(HomeLibrary.GenreItemsOf(null, _ => drama));
    }

    [Fact]
    public void ListsStudiosWithNames()
    {
        Assert.Equal(["A24", "Legendary"], HomeLibrary.StudiosOf(["A24", "", "Legendary"]));
    }

    [Fact]
    public void ReadsPeoplesIdentifiersLeavingOutWhatIsntOne()
    {
        var person = Guid.NewGuid();

        Assert.Equal([person, person], HomeLibrary.PersonIdsOf([person.ToString("N"), "nobody", person.ToString()]));
    }

    [Fact]
    public void PutsWhatsFoundInTheOrderAsked()
    {
        Guid[] ids = [Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid()];
        Listed[] found = [new("third") { Id = ids[2] }, new("first") { Id = ids[0] }];

        var items = HomeLibrary.InOrderAsked([ids[0], ids[1], ids[2], ids[0]], found, item => item.Id);

        Assert.Equal(["first", "third", "first"], items.Select(item => item.Name));
    }

    [Fact]
    public void ListsItemsByTMDbIDTheFirstOfEachOnce()
    {
        Guid[] ids = [Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid()];

        var found = HomeLibrary.ByTmdbId([(ids[0], 603), (ids[1], null), (ids[2], 603)]);

        Assert.Equal(ids[0], Assert.Single(found).Value);
    }

    [Fact]
    public void KeepsOnlyTheMoviesOfEachRecommendation()
    {
        var watched = Guid.NewGuid();
        var movie = Item("Arrival", LibraryItemKind.Movie);

        var kept = HomeLibrary.Kept(
        [
            new(RecommendationType.SimilarToRecentlyPlayed, "Dune", watched, [Item("Trailer", LibraryItemKind.Other), movie]),
            new(RecommendationType.HasActorFromRecentlyPlayed, "Amy Adams", Guid.NewGuid(), [Item("Show", LibraryItemKind.Series)]),
        ]);

        var recommendation = Assert.Single(kept);
        Assert.Equal(new LibraryRecommendation(HomeRowReason.Watched, "Dune", watched, recommendation.Items), recommendation);
        Assert.Equal([movie], recommendation.Items);
    }

    [Fact]
    public void LeavesOutARecommendationWithoutANameToSayWhatItsFor()
    {
        var movie = Item("Arrival", LibraryItemKind.Movie);

        Assert.Empty(HomeLibrary.Kept(
        [
            new(RecommendationType.SimilarToLikedItem, "", Guid.NewGuid(), [movie]),
            new(RecommendationType.HasLikedDirector, null, Guid.NewGuid(), [movie]),
        ]));
    }

    [Fact]
    public void ListsEachRecommendationOnceAsTheAppDoes()
    {
        var dune = Guid.NewGuid();
        var otherDune = Guid.NewGuid();
        var movie = Item("Arrival", LibraryItemKind.Movie);

        var kept = HomeLibrary.Kept(
        [
            new(RecommendationType.SimilarToRecentlyPlayed, "Dune", dune, [movie]),
            new(RecommendationType.SimilarToRecentlyPlayed, "Dune", dune, [movie]),
            new(RecommendationType.SimilarToRecentlyPlayed, "Dune", otherDune, [movie]),
            new(RecommendationType.SimilarToLikedItem, "Dune", dune, [movie]),
            new(RecommendationType.HasDirectorFromRecentlyPlayed, "Denis Villeneuve", Guid.NewGuid(), [movie]),
            new(RecommendationType.HasLikedDirector, "Denis Villeneuve", Guid.NewGuid(), [movie]),
        ]);

        Assert.Equal(
            [(HomeRowReason.Watched, (Guid?)dune), (HomeRowReason.Watched, otherDune), (HomeRowReason.Liked, dune), (HomeRowReason.DirectedBy, null)],
            kept.Select(recommendation => (recommendation.Reason, recommendation.BaselineId)));
    }

    [Fact]
    public void SaysOfNoMovieWhereJellyfinGivesNone()
    {
        var kept = HomeLibrary.Kept([new(RecommendationType.SimilarToLikedItem, "Dune", Guid.Empty, [Item("Arrival", LibraryItemKind.Movie)])]);

        Assert.Null(Assert.Single(kept).BaselineId);
    }

    [Fact]
    public void ReadsTheServersTimesAsUTC()
    {
        var time = new DateTime(2026, 12, 19, 8, 30, 0);

        Assert.Equal(new DateTimeOffset(2026, 12, 19, 8, 30, 0, TimeSpan.Zero), HomeLibrary.UtcOf(time));
        Assert.Equal(new DateTimeOffset(2026, 12, 19, 8, 30, 0, TimeSpan.Zero), HomeLibrary.UtcOf(DateTime.SpecifyKind(time, DateTimeKind.Utc)));
        var local = DateTime.SpecifyKind(time, DateTimeKind.Local);
        Assert.Equal(new DateTimeOffset(local), HomeLibrary.UtcOf(local));
        Assert.Equal(TimeSpan.Zero, HomeLibrary.UtcOf(local).Offset);
    }

    [Fact]
    public void MakesOptionsAsTheServersEndpointsDo()
    {
        var defaults = new DtoOptions();

        var options = HomeLibrary.Options([ItemFields.Genres], null, null, null, []);

        Assert.Equal([ItemFields.Genres], options.Fields);
        Assert.True(options.EnableImages);
        Assert.Equal(defaults.EnableUserData, options.EnableUserData);
        Assert.Equal(defaults.ImageTypeLimit, options.ImageTypeLimit);
        Assert.Equal(defaults.ImageTypes, options.ImageTypes);
    }

    [Fact]
    public void MakesOptionsWithWhatsAskedFor()
    {
        var options = HomeLibrary.Options(HomeLibrary.CardFields, false, false, 1, HomeLibrary.CardImageTypes);

        Assert.False(options.EnableImages);
        Assert.False(options.EnableUserData);
        Assert.Equal(1, options.ImageTypeLimit);
        Assert.Equal(HomeLibrary.CardImageTypes, options.ImageTypes);
    }

    [Fact]
    public void AsksForProviderIDsOnce()
    {
        var options = HomeLibrary.WithProviderIds(HomeLibrary.Options([ItemFields.Genres], false, true, null, []));
        var card = HomeLibrary.WithProviderIds(HomeLibrary.Options(HomeLibrary.CardFields, true, true, 1, HomeLibrary.CardImageTypes));

        Assert.Equal([ItemFields.Genres, ItemFields.ProviderIds], options.Fields);
        Assert.Equal(HomeLibrary.CardFields, card.Fields);
        Assert.Equal(5, HomeLibrary.CardFields.Length);
    }

    private static LibraryItem Item(string name, LibraryItemKind kind, Guid? showId = null, Guid? id = null) =>
        new() { Id = id ?? Guid.NewGuid(), Name = name, Kind = kind, ShowId = showId };

    private static PersonInfo Person(string name, PersonKind kind, int? sortOrder) =>
        new() { Name = name, Type = kind, SortOrder = sortOrder };

    private sealed class Listed(string name)
    {
        public string Name { get; } = name;

        public Guid Id { get; init; } = Guid.NewGuid();
    }
}
