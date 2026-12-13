import PortfolioShared
import SwiftUI
import Testing

@testable import PortfolioSharedUI

@MainActor
struct MediaCardViewModelTests {
    let viewModel = MediaCardViewModel(item: MediaItem.samples[0])

    @Test func isAPosterWhileItsHierarchyIsAtTheRoot() {
        #expect(viewModel.form(in: .root) == .poster)
    }

    @Test func isAPlatterOnceItsHierarchyEntersThePreview() {
        #expect(viewModel.form(in: .preview) == .platter)
    }

    @Test func fillsTheScreenWhenAPreviewedCardIsSetToTheRoot() {
        viewModel.viewState = .root
        #expect(viewModel.form(in: .preview) == .fullScreen)
    }

    @Test func viewsAreAtTheRootUnlessTheirHierarchySaysOtherwise() {
        #expect(EnvironmentValues().viewState == .root)
    }

    @Test func updatesItsDetailTextWhenTheContentChanges() {
        viewModel.item = MediaItem.samples[1]
        #expect(viewModel.detailInfo.title == MediaItem.samples[1].name)
    }

    @Test func aShowsCardDescribesItsNextEpisodeAndPlaySaysHowFarIntoItTheUserIs() {
        let updates = UserDataUpdates()
        let show = MediaItem(id: "stick", name: "Stick", kind: .series, overview: "A golf pro.")
        let card = MediaCardViewModel(item: show, userDataUpdates: updates)
        let next = MediaItem(
            id: "stick-2",
            name: "Episode 2",
            kind: .episode,
            overview: "The second.",
            runtime: .seconds(2_700),
            episode: EpisodeInfo(seriesName: "Stick", seriesID: "stick", seasonNumber: 1, episodeNumber: 2)
        )
        #expect(!card.canResume)

        card.show(nextEpisode: next)

        #expect(card.detailInfo.episodeLead == "S1, E2 · Episode 2")
        #expect(card.detailInfo.overview == "The second.")
        #expect(!card.canResume)
        #expect(card.timeRemainingLabel == "45m")

        // Played partway since: Play resumes it, saying how much is left.
        updates.update(UserData(playbackPosition: .seconds(900), lastPlayed: .now), for: next.id)
        #expect(card.canResume)
        #expect(card.progress == 1.0 / 3)
        #expect(card.timeRemainingLabel == "30m")

        // Given the show as loaded again, as Home does as the player closes, it still describes it.
        card.item = show
        #expect(card.detailInfo.episodeLead == "S1, E2 · Episode 2")
        #expect(card.detailInfo.overview == "The second.")
        #expect(card.canResume)
    }

    @Test func onlyAShowsCardTakesANextEpisode() {
        let movie = MediaCardViewModel(item: MediaItem(id: "dune", name: "Dune", kind: .movie, overview: "Spice."))
        let episode = MediaItem(id: "stick-2", name: "Episode 2", kind: .episode, episode: EpisodeInfo(seriesID: "stick", seasonNumber: 1, episodeNumber: 2))

        movie.show(nextEpisode: episode)

        #expect(movie.nextEpisode == nil)
        #expect(movie.detailInfo.episodeLead == nil)
    }

    @Test func showsTheLogoOnlyOnceThePosterWidens() {
        #expect(!viewModel.showsLogo(in: .root))

        viewModel.isExtended = true

        #expect(viewModel.showsLogo(in: .root))
        // Platters show their details instead.
        #expect(!viewModel.showsLogo(in: .preview))
    }

    @Test func showsTheDetailsOnlyOnceItIsBiggerThanAPoster() {
        #expect(!viewModel.showsDetails(in: .root))
        #expect(viewModel.showsDetails(in: .preview))

        viewModel.viewState = .root
        #expect(viewModel.showsDetails(in: .preview))
    }

    @Test func hidesItsLabelsWhileTheyAreOff() {
        viewModel.isExtended = true
        viewModel.showsLabels = false
        #expect(!viewModel.showsLogo(in: .root))
        #expect(!viewModel.showsDetails(in: .preview))
    }

    @Test func drawsItsPlaceInARankingOnItsPosterOnlyAndOutOfTheMotion() {
        let ranked = MediaCardViewModel(item: MediaItem.samples[2])
        ranked.rank = 3

        #expect(ranked.rankLabel == "3")
        #expect(ranked.posterLabel == "Number 3, \(MediaItem.samples[2].name)")
        #expect(ranked.showsRank(in: .root))
        #expect(!ranked.showsRank(in: .preview))
        // It stays out of the motion, as the other labels do.
        ranked.showsLabels = false
        #expect(!ranked.showsRank(in: .root))
        // A card that isn't ranked has no place to draw, and is labelled by its name alone.
        #expect(viewModel.rankLabel == nil)
        #expect(!viewModel.showsRank(in: .root))
        #expect(viewModel.posterLabel == MediaItem.samples[0].name)
    }

    @Test func marksAMovieBeyondTheServerOnItsPosterWithItsLabels() {
        let suggestion = MediaCardViewModel(item: MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false))

        #expect(suggestion.isRequestable)
        // Not asked for, as far as anyone knows.
        #expect(suggestion.requestStatus == .notRequested)
        #expect(suggestion.requestLabel == "Request Movie")
        #expect(suggestion.requestIndicator == .requestable)
        #expect(suggestion.showsRequestIndicator(in: .root))
        // A platter's bottom runs off the screen, and full screen, its page offers Request.
        #expect(!suggestion.showsRequestIndicator(in: .preview))
        suggestion.viewState = .root
        #expect(!suggestion.showsRequestIndicator(in: .preview))
        // It stays out of the motion, as the other labels do.
        suggestion.showsLabels = false
        #expect(!suggestion.showsRequestIndicator(in: .root))
        // What's on the server isn't marked.
        #expect(!viewModel.isRequestable)
        #expect(viewModel.requestStatus == nil)
        #expect(viewModel.requestLabel == nil)
        #expect(viewModel.requestIndicator == nil)
        #expect(!viewModel.showsRequestIndicator(in: .root))
    }

    @Test(arguments: [
        (MediaRequest.Status.notRequested, "Request Movie", MediaRequestIndicator?.some(.requestable)),
        // One declined can be asked for again.
        (.declined, "Request Movie", .requestable),
        (.requested, "Requested", .requested),
        // Approved, with nothing downloading yet: the ring, empty.
        (.approved, "Approved", .approved(progress: 0)),
        (.downloading(progress: 0.4), "Downloading", .approved(progress: 0.4)),
        (.available, "Available", nil),
    ])
    func saysWhereAskingForAMovieBeyondTheServerHasGotTo(_ status: MediaRequest.Status, label: String, indicator: MediaRequestIndicator?) {
        let card = MediaCardViewModel(item: MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false, requestStatus: status))

        #expect(card.requestLabel == label)
        #expect(card.requestIndicator == indicator)
    }

    @Test(arguments: [
        (MediaRequest.Status.notRequested, "Request Show", MediaRequestIndicator?.some(.requestable)),
        (.declined, "Request Show", .requestable),
        // Some of its seasons are on the server, and the rest can be asked for.
        (.partiallyAvailable, "Request Episodes", .requestable),
        (.requested, "Requested", .requested),
        (.available, "Available", nil),
    ])
    func saysWhereAskingForAShowBeyondTheServerHasGotTo(_ status: MediaRequest.Status, label: String, indicator: MediaRequestIndicator?) {
        let card = MediaCardViewModel(item: MediaItem(id: "seerr-tv-3", name: "Severance", kind: .series, isOnServer: false, requestStatus: status))

        #expect(card.requestLabel == label)
        #expect(card.requestIndicator == indicator)
    }

    @Test func showsARequestMadeSinceItLoadedOnEveryCardOfIt() {
        let updates = MediaRequestUpdates()
        let item = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false, requestStatus: .notRequested)
        let card = MediaCardViewModel(item: item, requestUpdates: updates)
        let other = MediaCardViewModel(item: item, requestUpdates: updates)

        updates.update(.requested, for: item.id)

        #expect(card.requestLabel == "Requested")
        #expect(other.requestLabel == "Requested")

        updates.update(.downloading(progress: 0.6), for: item.id)

        #expect(card.requestLabel == "Downloading")
        #expect(other.requestIndicator == .approved(progress: 0.6))
    }

    @Test func darkensOnlyThePlattersThatAreNotHighlighted() {
        #expect(viewModel.isDimmed(in: .preview))
        #expect(!viewModel.isDimmed(in: .root))

        viewModel.isFocused = true
        #expect(!viewModel.isDimmed(in: .preview))

        viewModel.isFocused = false
        viewModel.viewState = .root
        #expect(!viewModel.isDimmed(in: .preview))
    }

    @Test func showsItsActionsWithItsDetailsAsDarkenedAsItIs() {
        #expect(viewModel.actionsOpacity(in: .root) == 0)

        viewModel.isFocused = true
        #expect(viewModel.actionsOpacity(in: .preview) == 1)

        viewModel.isFocused = false
        #expect(viewModel.actionsOpacity(in: .preview) == 1 - MediaCardView.Metrics.dimmedOpacity)

        viewModel.showsLabels = false
        #expect(viewModel.actionsOpacity(in: .preview) == 0)
    }

    // MARK: Artwork

    /// Answers with a URL naming what was asked for, for any image the item has.
    struct DescribingImages: MediaImageResolver {
        func url(for item: MediaItem, _ kind: MediaImageKind, pixelSize: CGSize) -> URL? {
            guard item.hasImage(kind) else { return nil }
            let kind = "\(kind)".replacing(" ", with: "")
            return URL(string: "https://images.test/\(item.id)/\(kind)/\(Int(pixelSize.width))x\(Int(pixelSize.height))")
        }

        func url(for person: Person, pixelSize: CGSize) -> URL? {
            person.imageTag == nil ? nil : URL(string: "https://images.test/people/\(person.id)/\(Int(pixelSize.width))x\(Int(pixelSize.height))")
        }
    }

    func card(_ images: [MediaImageKind: String]) -> MediaCardViewModel {
        let card = MediaCardViewModel(item: MediaItem(id: "movie", name: "Arrival", kind: .movie, images: images), images: DescribingImages())
        card.posterArtworkSize = CGSize(width: 500, height: 800)
        card.landscapeArtworkSize = CGSize(width: 3900, height: 2200)
        return card
    }

    @Test func fetchesThePosterAtAPostersSize() {
        #expect(card([.primary: "p"]).posterArtworkURL?.absoluteString == "https://images.test/movie/primary/500x800")
    }

    @Test func fetchesLandscapeArtAtTheScreensSize() {
        let url = card([.primary: "p", .backdrop(): "b"]).landscapeArtworkURL
        #expect(url?.absoluteString == "https://images.test/movie/backdrop(index:0)/3900x2200")
    }

    @Test func prefersTheBackdropThenTheThumbnailThenThePosterForLandscapeArt() {
        #expect(card([.primary: "p", .thumb: "t", .backdrop(): "b"]).landscapeArtworkKind == .backdrop())
        #expect(card([.primary: "p", .thumb: "t"]).landscapeArtworkKind == .thumb)
        #expect(card([.primary: "p"]).landscapeArtworkKind == .primary)
    }

    @Test func waitsForTheSizesBeforeFetchingArtwork() {
        let card = MediaCardViewModel(item: MediaItem(id: "movie", name: "Arrival", kind: .movie, images: [.primary: "p"]), images: DescribingImages())
        #expect(card.posterArtworkURL == nil)
        #expect(card.landscapeArtworkURL == nil)
    }

    @Test func showsLandscapeArtOnceThePosterWidens() {
        let card = card([.primary: "p", .backdrop(): "b"])
        #expect(!card.showsLandscapeArtwork(in: .root))

        card.isExtended = true

        #expect(card.showsLandscapeArtwork(in: .root))
    }

    @Test func showsLandscapeArtAsAPlatterAndFullScreen() {
        let card = card([.primary: "p", .backdrop(): "b"])
        #expect(card.showsLandscapeArtwork(in: .preview))

        card.viewState = .root

        #expect(card.showsLandscapeArtwork(in: .preview))
    }

    @Test func loadsLandscapeArtAheadOfTimeOnlyWhileWarm() {
        let card = card([.primary: "p", .backdrop(): "b"])
        #expect(!card.loadsLandscapeArtwork(in: .root))

        card.isWarm = true

        #expect(card.loadsLandscapeArtwork(in: .root))
        #expect(!card.showsLandscapeArtwork(in: .root))
    }

    @Test func fetchesTheLogoAtTheMostItTakesUp() {
        let card = card([.primary: "p", .logo: "l"])
        card.logoArtworkSize = CGSize(width: 500, height: 200)
        #expect(card.logoArtworkURL?.absoluteString == "https://images.test/movie/logo/500x200")
    }

    @Test func showsTheLogoInPlaceOfTheTitleInTheDetails() {
        let card = card([.primary: "p", .logo: "l"])
        #expect(card.detailInfo.logoURL == nil)

        card.logoArtworkSize = CGSize(width: 1100, height: 400)

        #expect(card.detailInfo.logoURL == card.logoArtworkURL)
        #expect(card.detailInfo.logoURL != nil)
    }

    @Test func showsTheTitleInTheDetailsWithoutALogo() {
        let card = card([.primary: "p"])
        card.logoArtworkSize = CGSize(width: 1100, height: 400)
        #expect(card.detailInfo.logoURL == nil)
    }

    @Test func hasNoLogoForAnItemWithoutOneSoItsTitleShows() {
        let card = card([.primary: "p"])
        card.logoArtworkSize = CGSize(width: 500, height: 200)
        #expect(card.logoArtworkURL == nil)
    }

    @Test func takesThePostersShapeFromTheItem() {
        let still = MediaItem(id: "episode", name: "Pilot", kind: .episode, primaryImageAspectRatio: 16.0 / 9)
        #expect(MediaCardViewModel(item: still).posterAspectRatio == 16.0 / 9)
    }

    @Test func drawsAMoviePostersShapeWhenTheItemDoesNotSay() {
        #expect(viewModel.posterAspectRatio == 2.0 / 3)
    }

    @Test(arguments: [(0.1, 0.5), (5.0, 2.4)])
    func keepsUnusualShapesWithinReason(_ ratio: Double, _ drawn: CGFloat) {
        let item = MediaItem(id: "odd", name: "Odd", kind: .movie, primaryImageAspectRatio: ratio)
        #expect(MediaCardViewModel(item: item).posterAspectRatio == drawn)
    }

    // MARK: Progress

    func card(runtime minutes: Int?, watched watchedMinutes: Int = 0, episode: EpisodeInfo? = nil) -> MediaCardViewModel {
        MediaCardViewModel(item: MediaItem(
            id: "item",
            name: "Item",
            kind: episode == nil ? .movie : .episode,
            runtime: minutes.map { .seconds($0 * 60) },
            userData: UserData(playbackPosition: .seconds(watchedMinutes * 60)),
            episode: episode
        ))
    }

    @Test func showsHowFarAlongAnItemIs() {
        let card = card(runtime: 100, watched: 25)
        #expect(card.progress == 0.25)
        #expect(card.timeLeftLabel == "1h 15m left")
        #expect(card.timeRemainingLabel == "1h 15m")
    }

    @Test func showsNoProgressForAnItemNotStartedYet() {
        let card = card(runtime: 45)
        #expect(card.progress == nil)
        #expect(card.timeLeftLabel == "45m left")
    }

    @Test func roundsTheTimeLeftUp() {
        let card = MediaCardViewModel(item: MediaItem(
            id: "item", name: "Item", kind: .movie, runtime: .seconds(600), userData: UserData(playbackPosition: .seconds(590))
        ))
        #expect(card.timeLeftLabel == "1m left")
    }

    @Test func showsNoTimeLeftWithoutAKnownLength() {
        #expect(card(runtime: nil).timeLeftLabel == nil)
    }

    @Test func saysPlayWhenTheresNowhereToResumeFromButResumesWhereTheServerSays() {
        let card = card(runtime: 100)
        #expect(!card.canResume)
        #expect(card.playLabel == "Play")
        // The user may have played it elsewhere since the card loaded.
        #expect(card.playStart == .resuming)
    }

    @Test func resumesWhereTheUserLeftOff() {
        let card = card(runtime: 100, watched: 25)
        #expect(card.canResume)
        #expect(card.playLabel == "Resume")
        #expect(card.playStart == .resuming)
    }

    @Test func showsWhereTheUserGotToInWhatTheyPlayedSinceItLoaded() {
        let updates = UserDataUpdates()
        let item = MediaItem(id: "item", name: "Item", kind: .movie, runtime: .seconds(100 * 60))
        let card = MediaCardViewModel(item: item, userDataUpdates: updates)

        updates.update(UserData(playbackPosition: .seconds(40 * 60), lastPlayed: .now), for: item.id)

        #expect(card.canResume)
        #expect(card.progress == 0.4)
        #expect(card.timeLeftLabel == "1h left")
    }

    @Test(arguments: [
        (EpisodeInfo(seasonNumber: 1, episodeNumber: 5), "S1E5"),
        (EpisodeInfo(seasonNumber: 12, episodeNumber: 103), "S12E103"),
        (EpisodeInfo(episodeNumber: 5), "E5"),
        (EpisodeInfo(seasonNumber: 1), nil),
    ])
    func namesAnEpisodeBySeasonAndNumber(_ episode: EpisodeInfo, _ label: String?) {
        #expect(card(runtime: 45, episode: episode).episodeLabel == label)
    }

    @Test func namesNoEpisodeForAMovie() {
        #expect(card(runtime: 120).episodeLabel == nil)
    }

    @Test func showsProgressOnlyOnAPosterThatShowsIt() {
        let card = card(runtime: 100, watched: 25)
        #expect(!card.showsProgressIndicator(in: .root))

        card.showsProgress = true
        #expect(card.showsProgressIndicator(in: .root))
        #expect(!card.showsProgressIndicator(in: .preview))

        card.showsLabels = false
        #expect(!card.showsProgressIndicator(in: .root))
    }

    @Test func fetchesLandscapeArtSmallerWhileAWideCardRests() {
        let card = card([.primary: "p", .backdrop(): "b"])
        card.restingLandscapeArtworkSize = CGSize(width: 1000, height: 600)
        #expect(card.landscapeArtworkURL?.absoluteString == "https://images.test/movie/backdrop(index:0)/1000x600")

        // Warm, it may grow, so it comes at the screen's size.
        card.isWarm = true
        #expect(card.landscapeArtworkURL?.absoluteString == "https://images.test/movie/backdrop(index:0)/3900x2200")
    }

    @Test func goesFromPosterToPlatterToFullScreen() {
        let card = card([.primary: "p", .backdrop(): "b"])
        #expect(card.form(in: .root) == .poster)
        #expect(card.form(in: .preview) == .platter)

        card.viewState = .root

        #expect(card.form(in: .preview) == .fullScreen)
    }

    @Test func goesStraightFromPosterToFullScreenWhenItsOwnLayerIsRootAlready() {
        let card = card([.primary: "p", .backdrop(): "b"])
        card.viewState = .root

        // Still a poster until its hierarchy enters the preview, and then full screen, never a platter.
        #expect(card.form(in: .root) == .poster)
        #expect(!card.showsLandscapeArtwork(in: .root))
        #expect(card.form(in: .preview) == .fullScreen)
        #expect(card.showsLandscapeArtwork(in: .preview))
    }

    @Test func hasNoArtworkWithoutSomewhereToGetIt() {
        viewModel.posterArtworkSize = CGSize(width: 500, height: 800)
        #expect(viewModel.posterArtworkURL == nil)
    }

    @Test func aPostersLandscapeArtCrossfadesLateInItsRowsOpening() {
        let opacity = MediaCardView.Metrics.landscapeOpacity(opened:)
        #expect(opacity(0) == 0)
        #expect(opacity(0.79) == 0)
        #expect(opacity(0.8) == 0)
        #expect(abs(opacity(0.84) - 0.5) < 0.0001)
        #expect(opacity(0.88) == 1)
        #expect(opacity(1) == 1)
        // It eases in and out, with no hard edges.
        #expect(opacity(0.81) < 0.1)
        #expect(opacity(0.87) > 0.9)
    }
}
