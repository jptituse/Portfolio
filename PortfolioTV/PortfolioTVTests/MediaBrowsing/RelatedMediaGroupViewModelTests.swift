import CoreGraphics
import PortfolioShared
import PortfolioSharedUI
import SwiftUI
import Testing

@testable import PortfolioTV

@MainActor
struct RelatedMediaGroupViewModelTests {
    let group = RelatedMediaGroup(id: "group", title: "Group", items: Array(MediaItem.samples.prefix(3)))
    let carouselFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    func makeViewModel(idleDelay: Duration = .seconds(60)) -> RelatedMediaGroupViewModel {
        RelatedMediaGroupViewModel(group: group, idleDelay: idleDelay)
    }

    func card(_ index: Int, in viewModel: RelatedMediaGroupViewModel) -> MediaCardViewModel {
        viewModel.card(for: group.items[index])
    }

    /// Waits for a poster to widen, for far longer than the short delays these tests use.
    func waitUntilExtended(_ card: MediaCardViewModel) async -> Bool {
        for _ in 0..<200 where !card.isExtended {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return card.isExtended
    }

    @Test func usesOneCardPerItem() {
        let viewModel = makeViewModel()
        #expect(card(0, in: viewModel) === card(0, in: viewModel))
        #expect(card(0, in: viewModel) !== card(1, in: viewModel))
    }

    @Test func givesPlattersOfMoviesBeyondTheServerRequestInPlaceOfACardsActions() {
        let suggestion = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false)
        let viewModel = RelatedMediaGroupViewModel(group: RelatedMediaGroup(id: "mixed", title: "Mixed", items: [group.items[0], suggestion]))

        #expect(!viewModel.isRequestable(at: 0))
        #expect(viewModel.isRequestable(at: 1))
        #expect(viewModel.card(for: suggestion).requestLabel == "Request Movie")
        #expect(viewModel.card(for: group.items[0]).requestLabel == nil)
        // Its platter says what its full-screen card says.
        let actions = viewModel.card(for: suggestion).requestActions(serverName: "Living Room")
        #expect(actions.title == "Request for Living Room")
        #expect(actions.indicator == .requestable)
        #expect(actions.isEnabled)
    }

    @Test func aPlatterOfAMovieBeyondTheServerFollowsARequestMadeElsewhere() {
        let suggestion = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false)
        let updates = MediaRequestUpdates()
        let viewModel = RelatedMediaGroupViewModel(
            group: RelatedMediaGroup(id: "mixed", title: "Mixed", items: [group.items[0], suggestion]),
            requestUpdates: updates
        )

        updates.update(.downloading(progress: 0.4), for: suggestion.id)

        let actions = viewModel.card(for: suggestion).requestActions(serverName: "Living Room")
        #expect(actions.title == "Requested")
        #expect(actions.indicator == .approved(progress: 0.4))
        #expect(!actions.isEnabled)
    }

    @Test func highlightsOnlyTheFocusedPoster() {
        let viewModel = makeViewModel()
        viewModel.posterFocused(group.items[0].id)
        viewModel.posterFocused(group.items[1].id)

        #expect(viewModel.highlightedItem == group.items[1].id)
        #expect(card(0, in: viewModel).isFocused == false)
        #expect(card(1, in: viewModel).isFocused == true)
    }

    @Test func widensAPosterFocusStaysOn() async {
        let viewModel = makeViewModel(idleDelay: .milliseconds(5))
        viewModel.posterFocused(group.items[0].id)

        #expect(await waitUntilExtended(card(0, in: viewModel)))
        #expect(viewModel.extendedItem == group.items[0].id)
        #expect(viewModel.isMakingRoomToExtend == false)
    }

    @Test func doesNotWidenAPosterFocusMovedOffOf() async {
        let viewModel = makeViewModel(idleDelay: .milliseconds(30))
        viewModel.posterFocused(group.items[0].id)
        viewModel.posterFocused(group.items[1].id)

        #expect(await waitUntilExtended(card(1, in: viewModel)))
        #expect(card(0, in: viewModel).isExtended == false)
    }

    @Test func aWidePosterGoesBackWhenFocusMovesToAnother() async {
        let viewModel = makeViewModel(idleDelay: .milliseconds(5))
        viewModel.posterFocused(group.items[0].id)
        #expect(await waitUntilExtended(card(0, in: viewModel)))

        viewModel.posterFocused(group.items[1].id)
        #expect(card(0, in: viewModel).isExtended == false)
    }

    @Test func aWidePosterGoesBackWhenFocusLeavesTheRow() async {
        let viewModel = makeViewModel(idleDelay: .milliseconds(5))
        viewModel.posterFocused(group.items[0].id)
        #expect(await waitUntilExtended(card(0, in: viewModel)))

        viewModel.focusLeft()
        #expect(card(0, in: viewModel).isExtended == false)
        #expect(card(0, in: viewModel).isFocused == false)
        #expect(viewModel.highlightedItem == nil)
    }

    @Test func openingTheRowStopsAPosterWideningOnItsOwn() async throws {
        let viewModel = makeViewModel(idleDelay: .milliseconds(20))
        viewModel.posterFocused(group.items[0].id)
        viewModel.willOpen(on: group.items[0].id)

        try await Task.sleep(for: .milliseconds(120))
        #expect(card(0, in: viewModel).isExtended == false)
    }

    @Test func theWidePosterFollowsTheHighlightWhileTheRowIsOpen() {
        let viewModel = makeViewModel()
        viewModel.willOpen(on: group.items[0].id)
        viewModel.extendHighlightedPoster()
        viewModel.highlightPlatter(group.items[2].id)

        #expect(card(0, in: viewModel).isExtended == false)
        #expect(card(0, in: viewModel).isFocused == false)
        #expect(card(2, in: viewModel).isExtended == true)
        #expect(card(2, in: viewModel).isFocused == true)
    }

    @Test func aWidePosterStaysWideWhenFocusReturnsToIt() {
        let viewModel = makeViewModel(idleDelay: .milliseconds(5))
        viewModel.willOpen(on: group.items[0].id)
        viewModel.extendHighlightedPoster()
        viewModel.posterFocused(group.items[0].id)

        #expect(card(0, in: viewModel).isExtended == true)
    }
}

// MARK: The open carousel

extension RelatedMediaGroupViewModelTests {
    @Test func measuresPostersFromTheCarouselsCorner() {
        let viewModel = makeViewModel()
        viewModel.posterMoved(group.items[1].id, to: CGRect(x: 400, y: 600, width: 250, height: 375))
        let layout = viewModel.carouselLayout(in: CGRect(x: 100, y: 50, width: 1920, height: 1080), layer: .root)

        #expect(layout.posterFrame(of: 1) == CGRect(x: 300, y: 550, width: 250, height: 375))
    }

    @Test func theOpenCardStartsLiftedLikeItsPoster() {
        typealias Metrics = RelatedMediaGroupCarouselView.Metrics
        let viewModel = makeViewModel()
        viewModel.willOpen(on: group.items[1].id)
        let layout = viewModel.carouselLayout(in: carouselFrame, layer: .root)
        #expect(layout.liftedIndex == 1)
        #expect(layout.liftScale == Metrics.liftScale(for: CGSize(width: 250, height: 375)))

        viewModel.extendHighlightedPoster()
        #expect(viewModel.carouselLayout(in: carouselFrame, layer: .root).liftScale == Metrics.liftScale(for: CGSize(width: RelatedMediaGroupPosterView.Metrics.extendedPosterWidth, height: 375)))

        viewModel.startsLifted = false
        #expect(viewModel.carouselLayout(in: carouselFrame, layer: .root).liftedIndex == nil)
    }

    // MARK: Items in progress

    func inProgress() -> RelatedMediaGroupViewModel {
        RelatedMediaGroupViewModel(
            group: RelatedMediaGroup(id: "continue", title: "Continue Watching", items: group.items, style: .inProgress),
            idleDelay: .milliseconds(10)
        )
    }

    @Test func showsItemsInProgressAsWideCardsWithHowFarAlongTheyAre() {
        let viewModel = inProgress()
        let card = viewModel.card(for: group.items[0])

        #expect(card.isExtended)
        #expect(card.showsProgress)
        #expect(viewModel.posterSize(of: card) == RelatedMediaGroupPosterView.Metrics.inProgressCardSize)
    }

    @Test func keepsCardsInProgressWideAndMakesNoRoomToWiden() async throws {
        let viewModel = inProgress()
        viewModel.posterFocused(group.items[0].id)
        viewModel.posterFocused(group.items[1].id)
        try await Task.sleep(for: .milliseconds(100))

        #expect(viewModel.card(for: group.items[0]).isExtended)
        #expect(viewModel.extensionRoom == 0)
        #expect(!viewModel.isMakingRoomToExtend)
    }

    @Test func fetchesTheLandscapeArtOfCardsInProgressAtTheirSizeUntilTheyMayGrow() {
        let viewModel = inProgress()
        viewModel.setScreen(scale: 2, size: CGSize(width: 1920, height: 1080))
        let card = viewModel.card(for: group.items[0])

        #expect(card.restingLandscapeArtworkSize == RemoteImageViewModel.requestSize(for: RelatedMediaGroupPosterView.Metrics.inProgressCardSize, scale: 2))
        #expect(card.landscapeArtworkSize == RemoteImageViewModel.requestSize(for: CGSize(width: 1920, height: 1080), scale: 2))
    }

    @Test func fetchesAPostersLandscapeArtAtTheScreensSizeOnly() {
        let viewModel = makeViewModel()
        viewModel.setScreen(scale: 2, size: CGSize(width: 1920, height: 1080))
        #expect(card(0, in: viewModel).restingLandscapeArtworkSize == nil)
    }

    @Test(arguments: [
        // Measured from 4K frames: points at rest, points wide lifted by tvOS's highlight alone.
        (CGSize(width: 250, height: 375), CGFloat(277)),
        (CGSize(width: 480, height: 270), 520),
        (CGSize(width: 667, height: 375), 707),
        (CGSize(width: 500, height: 750), 527),
    ])
    func knowsHowMuchTvOSLiftsACard(_ size: CGSize, _ lifted: CGFloat) {
        let scale = RelatedMediaGroupCarouselView.Metrics.systemLiftScale(for: size)
        #expect(abs(size.width * scale - lifted) < 0.5)
    }

    @Test(arguments: [CGSize(width: 250, height: 375), CGSize(width: 480, height: 270), CGSize(width: 500, height: 750)])
    func liftsAFocusedPosterHalfAgainAsMuchAsTvOS(_ size: CGSize) {
        typealias Metrics = RelatedMediaGroupCarouselView.Metrics
        let system = Metrics.systemLiftScale(for: size)
        #expect(abs(Metrics.liftScale(for: size) - (1 + (system - 1) * 1.5)) < 0.000_1)
        // The poster's own scale makes up the rest, around tvOS's highlight.
        #expect(abs(system * Metrics.addedLiftScale(for: size) - Metrics.liftScale(for: size)) < 0.000_1)
        // Its longer side grows by 60 points.
        #expect(abs(max(size.width, size.height) * (Metrics.liftScale(for: size) - 1) - 60) < 0.000_1)
    }

    @Test func focusComesBackToTheOpenCardOrToItsActionsOnceItHasExpanded() {
        let viewModel = makeViewModel()
        viewModel.willOpen(on: group.items[1].id)
        #expect(viewModel.openCardFocus == .platter(group.items[1].id))

        viewModel.openCard.viewState = .root
        #expect(viewModel.openCardIsExpanded)
        #expect(viewModel.openCardFocus == .detail(group.items[1].id))
    }
    // MARK: Rankings

    func ranked() -> RelatedMediaGroupViewModel {
        RelatedMediaGroupViewModel(
            group: RelatedMediaGroup(id: "top", title: "Top 10 Movies Today", items: group.items, style: .ranked),
            idleDelay: .milliseconds(10)
        )
    }

    @Test func drawsARankingsPostersTwiceAsBigAndTwiceAsFarApart() {
        let viewModel = ranked()
        let card = viewModel.card(for: group.items[0])

        #expect(viewModel.posterSize(of: card) == CGSize(width: 500, height: 750))
        #expect(viewModel.posterSpacing == 2 * RelatedMediaGroupPosterView.Metrics.posterSpacing)
        #expect(makeViewModel().posterSpacing == RelatedMediaGroupPosterView.Metrics.posterSpacing)
    }

    @Test func givesEachOfARankingsCardsItsPlace() {
        let viewModel = ranked()

        #expect(viewModel.card(for: group.items[0]).rank == 1)
        #expect(viewModel.card(for: group.items[2]).rank == 3)
        #expect(viewModel.card(for: group.items[2]).posterLabel == "Number 3, \(group.items[2].name)")
        // A row of posters ranks nothing.
        #expect(card(0, in: makeViewModel()).rank == nil)
        #expect(card(0, in: makeViewModel()).posterLabel == group.items[0].name)
    }

    @Test func marksASpecialSectionsCardsAsLarge() {
        // Their logo is bigger once they've widened.
        #expect(ranked().card(for: group.items[0]).hasLargePoster)
        #expect(!card(0, in: makeViewModel()).hasLargePoster)
    }

    @Test func widensARankingsPostersAtTheirOwnHeight() async throws {
        let viewModel = ranked()
        let card = viewModel.card(for: group.items[0])
        // A 16:9 thumbnail at its height.
        #expect(abs(viewModel.extendedPosterWidth - 750 * 16 / 9) < 0.01)
        let wide = CGSize(width: viewModel.extendedPosterWidth, height: 750)
        viewModel.posterFocused(group.items[0].id)
        #expect(viewModel.extensionRoom == wide.width - 500)
        try await Task.sleep(for: .milliseconds(100))

        #expect(card.isExtended)
        #expect(viewModel.posterSize(of: card) == wide)
        // Its row opens and closes onto it wide, as a row's does.
        viewModel.willOpen(on: group.items[2].id)
        viewModel.extendHighlightedPoster()
        #expect(viewModel.posterSize(of: viewModel.card(for: group.items[2])) == wide)
        // A row of posters widens its own to a 16:9 thumbnail at its height.
        #expect(makeViewModel().extendedPosterWidth == RelatedMediaGroupPosterView.Metrics.extendedPosterWidth)
    }

    @Test func theOpenCardStartsOnARankingsLiftedPoster() {
        let viewModel = ranked()
        viewModel.willOpen(on: group.items[1].id)
        let layout = viewModel.carouselLayout(in: carouselFrame, layer: .root)

        #expect(layout.liftScale == RelatedMediaGroupCarouselView.Metrics.liftScale(for: CGSize(width: 500, height: 750)))
    }

    @Test func fetchesARankingsPostersAtTheirSize() {
        let viewModel = ranked()
        viewModel.setScreen(scale: 2, size: CGSize(width: 1920, height: 1080))

        #expect(viewModel.card(for: group.items[0]).posterArtworkSize == RemoteImageViewModel.requestSize(for: CGSize(width: 500, height: 750), scale: 2))
        #expect(viewModel.card(for: group.items[0]).restingLandscapeArtworkSize == nil)
    }

    // MARK: Artwork

    @Test func givesEveryCardTheSizesToFetchArtworkAt() {
        let viewModel = makeViewModel()
        let existing = card(0, in: viewModel)

        viewModel.setScreen(scale: 2, size: CGSize(width: 1920, height: 1080))

        // A movie poster as drawn in the row, the whole screen, and the logo in the details, in pixels.
        #expect(existing.posterArtworkSize == CGSize(width: 500, height: 800))
        #expect(existing.landscapeArtworkSize == CGSize(width: 3900, height: 2200))
        #expect(existing.logoArtworkSize == RemoteImageViewModel.requestSize(for: MediaCardView.Metrics.detailsLogoSize, scale: 2))
        // Cards made afterwards get them too.
        #expect(card(2, in: viewModel).landscapeArtworkSize == CGSize(width: 3900, height: 2200))
    }

    @Test func fetchesAWidePosterAtItsOwnShape() {
        let still = MediaItem(id: "still", name: "Pilot", kind: .episode, primaryImageAspectRatio: 16.0 / 9)
        let viewModel = RelatedMediaGroupViewModel(group: RelatedMediaGroup(id: "g", title: "G", items: [still]))
        viewModel.setScreen(scale: 2, size: CGSize(width: 1920, height: 1080))

        #expect(viewModel.card(for: still).posterArtworkSize == CGSize(width: 1400, height: 800))
    }

    // MARK: Poster sizes

    typealias PosterMetrics = RelatedMediaGroupPosterView.Metrics

    func row(of ratios: [Double?]) -> (RelatedMediaGroupViewModel, [MediaItem]) {
        let items = ratios.enumerated().map { MediaItem(id: "item-\($0.offset)", name: "Item", kind: .movie, primaryImageAspectRatio: $0.element) }
        return (RelatedMediaGroupViewModel(group: RelatedMediaGroup(id: "g", title: "G", items: items), idleDelay: .seconds(60)), items)
    }

    @Test func drawsEachPosterInItsOwnShape() {
        let (viewModel, items) = row(of: [nil, 16.0 / 9])

        #expect(viewModel.posterSize(of: viewModel.card(for: items[0])) == PosterMetrics.posterSize)
        #expect(viewModel.posterSize(of: viewModel.card(for: items[1])).width == PosterMetrics.posterSize.height * 16 / 9)
    }

    @Test func widensANarrowPosterToTheWideWidth() {
        let (viewModel, items) = row(of: [nil])
        let card = viewModel.card(for: items[0])

        card.isExtended = true

        #expect(viewModel.posterSize(of: card).width == PosterMetrics.extendedPosterWidth)
    }

    @Test func neverNarrowsAPosterWiderThanTheWideWidth() {
        let (viewModel, items) = row(of: [2.39])
        let card = viewModel.card(for: items[0])
        let resting = viewModel.posterSize(of: card)

        card.isExtended = true

        #expect(viewModel.posterSize(of: card) == resting)
        #expect(resting.width > PosterMetrics.extendedPosterWidth)
    }

    @Test func makesAsMuchRoomAsTheHighlightedPosterGrows() {
        let (viewModel, items) = row(of: [nil, 16.0 / 9])

        viewModel.posterFocused(items[0].id)
        #expect(viewModel.extensionRoom == PosterMetrics.extendedPosterWidth - PosterMetrics.posterSize.width)

        // A 16:9 poster is as wide as it gets already.
        viewModel.posterFocused(items[1].id)
        #expect(viewModel.extensionRoom == 0)
    }

    @Test func warmsTheHighlightedCardAndThoseBesideIt() {
        let group = RelatedMediaGroup(id: "long", title: "Long", items: Array(MediaItem.samples.prefix(8)))
        let viewModel = RelatedMediaGroupViewModel(group: group, idleDelay: .seconds(60))

        viewModel.posterFocused(group.items[4].id)

        let warm = group.items.filter { viewModel.card(for: $0).isWarm }.map(\.id)
        let reach = RelatedMediaGroupCarouselView.Metrics.neighborsDrawn
        #expect(warm == group.items[(4 - reach)...(4 + reach)].map(\.id))
    }

    @Test func coolsTheCardsFocusLeaves() {
        let viewModel = makeViewModel()
        viewModel.posterFocused(group.items[0].id)

        viewModel.focusLeft()

        #expect(group.items.allSatisfy { !viewModel.card(for: $0).isWarm })
    }

    @Test func warmsAroundThePlatterTheRowSlidesTo() {
        let group = RelatedMediaGroup(id: "long", title: "Long", items: Array(MediaItem.samples.prefix(8)))
        let viewModel = RelatedMediaGroupViewModel(group: group, idleDelay: .seconds(60))
        viewModel.posterFocused(group.items[0].id)

        viewModel.highlightPlatter(group.items[5].id)

        #expect(!viewModel.card(for: group.items[0]).isWarm)
        #expect(viewModel.card(for: group.items[7]).isWarm)
    }

    @Test func drawsThePostersFromTheStartAndAlwaysAheadOfFocus() {
        let group = RelatedMediaGroup(id: "long", title: "Long", items: Array(MediaItem.samples.prefix(20)))
        let viewModel = RelatedMediaGroupViewModel(group: group, idleDelay: .seconds(60))
        let ahead = RelatedMediaGroupPosterView.Metrics.postersDrawnAhead
        #expect(viewModel.isDrawn(ahead - 1))
        #expect(!viewModel.isDrawn(ahead))

        viewModel.posterFocused(group.items[3].id)
        #expect(viewModel.isDrawn(3 + ahead))
        #expect(!viewModel.isDrawn(4 + ahead))

        // Never fewer once focus goes back, nor when the open row slides further along.
        viewModel.posterFocused(group.items[0].id)
        #expect(viewModel.isDrawn(3 + ahead))
        viewModel.willOpen(on: group.items[0].id)
        viewModel.highlightPlatter(group.items[6].id)
        #expect(viewModel.isDrawn(6 + ahead))
    }
}

// MARK: Scrolling on from a wide poster

extension RelatedMediaGroupViewModelTests {
    /// A row of 20 movie posters, 1760 points wide inside 80-point margins as on Home, with focus on the
    /// 19th. Wide, it runs from 5220 to 5886.67, and the row to 6176.67; the row is scrolled to show it
    /// at the trailing edge, which pushed the last poster out of view. Narrow, the row ends at 5760.
    func rowOfTwenty(
        focusingOn index: Int = 18,
        isExtended: Bool = true,
        scrolledTo offset: CGFloat = 4046.67
    ) -> RelatedMediaGroupViewModel {
        let group = RelatedMediaGroup(id: "long", title: "Long", items: MediaItem.samples)
        let viewModel = RelatedMediaGroupViewModel(group: group, idleDelay: .seconds(60))
        viewModel.posterFocused(group.items[index].id)
        viewModel.card(for: group.items[index]).isExtended = isExtended
        viewModel.rowScrolled(ScrollGeometry(
            contentOffset: CGPoint(x: offset, y: 0),
            contentSize: CGSize(width: isExtended ? 6176.67 : 5760, height: 423),
            contentInsets: EdgeInsets(top: 0, leading: 80, bottom: 0, trailing: 80),
            containerSize: CGSize(width: 1760, height: 423)
        ))
        return viewModel
    }

    /// A row of 20 movie posters at rest, at its start, 1760 points wide inside 80-point margins as on
    /// Home: poster `i` runs from `i × 290` to 250 points on, 666.67 wide once it widens.
    func rowAtRest(idleDelay: Duration = .seconds(60)) -> RelatedMediaGroupViewModel {
        let viewModel = RelatedMediaGroupViewModel(group: RelatedMediaGroup(id: "long", title: "Long", items: MediaItem.samples), idleDelay: idleDelay)
        viewModel.rowScrolled(ScrollGeometry(
            contentOffset: CGPoint(x: -80, y: 0),
            contentSize: CGSize(width: 5760, height: 423),
            contentInsets: EdgeInsets(top: 0, leading: 80, bottom: 0, trailing: 80),
            containerSize: CGSize(width: 1760, height: 423)
        ))
        return viewModel
    }

    @Test func aPosterWideningPastTheRowsEdgePushesThePostersAlongAsFarAsItReaches() {
        let viewModel = rowAtRest()
        let items = viewModel.group.items
        // It ends 1450 + 666.67 in, 356.67 past the row's 1760.
        #expect(abs(viewModel.shift(toShowWidening: items[5].id) - 356.67) < 0.01)
        // One that fits pushes nothing.
        #expect(viewModel.shift(toShowWidening: items[1].id) == 0)
    }

    @Test func onceAPosterHasWidenedPastTheRowsEdgeTheRowScrollsInPlaceOfThePush() async {
        let viewModel = rowAtRest(idleDelay: .milliseconds(5))
        let items = viewModel.group.items
        var scrolledTo: MediaItem.ID?
        viewModel.scrollToPosterEnd = { scrolledTo = $0 }
        viewModel.posterFocused(items[5].id)

        #expect(await waitUntilExtended(viewModel.card(for: items[5])))
        for _ in 0..<100 where scrolledTo == nil { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(scrolledTo == items[5].id)
        #expect(viewModel.widenShift == 0)
    }

    @Test func aPosterWideningInViewScrollsNothing() async throws {
        let viewModel = rowAtRest(idleDelay: .milliseconds(5))
        let items = viewModel.group.items
        var scrolledTo: MediaItem.ID?
        viewModel.scrollToPosterEnd = { scrolledTo = $0 }
        viewModel.posterFocused(items[1].id)

        #expect(await waitUntilExtended(viewModel.card(for: items[1])))
        try await Task.sleep(for: .milliseconds(100))
        #expect(scrolledTo == nil)
    }

    @Test func theRowOpensOnAPosterPastItsEdgeWithoutWideningIt() {
        let viewModel = rowAtRest()
        let items = viewModel.group.items
        // It would reach past the row's edge, which would scroll under the cards.
        viewModel.posterFocused(items[5].id)
        viewModel.willOpen(on: items[5].id)
        viewModel.extendHighlightedPosterInPlace()
        #expect(!viewModel.card(for: items[5]).isExtended)

        // One that fits widens, so closing lands on it as wide as its card.
        let other = rowAtRest()
        other.posterFocused(items[1].id)
        other.willOpen(on: items[1].id)
        other.extendHighlightedPosterInPlace()
        #expect(other.card(for: items[1]).isExtended)
    }

    /// What tvOS shows, in the row's content, with the part in view starting at `x`.
    func shown(from x: CGFloat) -> CGRect {
        CGRect(x: x, y: 0, width: 1760, height: 423)
    }

    @Test func movingOnToTheLastPosterKeepsTheRowWhereItIsAsTheWidePosterNarrows() {
        let viewModel = rowOfTwenty()

        // tvOS aims for the last poster as the row is, with the wide poster still wide: past its end
        // once the wide poster has narrowed.
        let target = viewModel.scrollTarget(for: shown(from: 6176.67 - 1760))

        #expect(abs(target.minX - 4126.67) < 0.01)
    }

    @Test func scrollingFurtherThanTheWidePosterNarrowsGoesThatMuchLess() {
        // The fifth poster, wide, from 1160 to 1826.67, at the trailing edge.
        let viewModel = rowOfTwenty(focusingOn: 4, scrolledTo: 66.67 - 80)

        let target = viewModel.scrollTarget(for: shown(from: 66.67 + 500))

        #expect(abs(target.minX - (66.67 + 500 - (PosterMetrics.extendedPosterWidth - PosterMetrics.posterSize.width))) < 0.01)
    }

    @Test func neverScrollsPastWhereTheRowEndsOnceAPosterHasNarrowed() {
        // Focus moved on from the wide poster at the row's end, and on again as it narrows.
        let viewModel = rowOfTwenty(isExtended: false, scrolledTo: 3920)

        // tvOS aims from the row partway there.
        let target = viewModel.scrollTarget(for: shown(from: 4000 + 150))

        #expect(target.minX == 4000)
    }

    @Test func leavesAScrollBackAlone() {
        let viewModel = rowOfTwenty()
        let back = shown(from: 4126.67 - 290)

        #expect(viewModel.scrollTarget(for: back) == back)
    }

    @Test func leavesTheScrollThatKeepsTheWidePosterInViewAlone() {
        let viewModel = rowOfTwenty()
        let widePoster = CGRect(x: 5220, y: 0, width: PosterMetrics.extendedPosterWidth, height: 375)

        #expect(viewModel.scrollTarget(for: widePoster) == widePoster)
    }

    @Test func leavesAScrollWithinTheRowAloneWithoutAWidePoster() {
        let viewModel = rowOfTwenty(isExtended: false, scrolledTo: 3000)
        let forward = shown(from: 3080 + 290)

        #expect(viewModel.scrollTarget(for: forward) == forward)
    }
}
