import Foundation
import PortfolioShared
import PortfolioSharedUI
import SwiftUI
import Testing

@testable import PortfolioTV

@MainActor
struct MediaBrowsingViewModelTests {
    let group = RelatedMediaGroup(id: "group", title: "Group", items: Array(MediaItem.samples.prefix(3)))
    let other = RelatedMediaGroup(id: "other", title: "Other", items: Array(MediaItem.samples.suffix(2)))

    @Test func makesOneViewModelPerGroupInOrder() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        #expect(viewModel.groups.map(\.group) == [group, other])
    }

    // MARK: Rows added

    @Test func rowsAddedAfterTheOthersJoinThemKeepingEachRowsState() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        let first = viewModel.groups[0]
        viewModel.focusMoved(to: .poster(group.items[1].id, group: group.id))
        let card = first.card(for: group.items[1])

        viewModel.setGroups([group, other])

        #expect(viewModel.groups.map(\.group) == [group, other])
        #expect(viewModel.groups[0] === first)
        #expect(first.highlightedItem == group.items[1].id)
        #expect(first.card(for: group.items[1]) === card)
    }

    @Test func rowsAddedFetchTheirArtworkForTheScreen() throws {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        viewModel.setScreen(scale: 2, size: CGSize(width: 1920, height: 1080))

        viewModel.setGroups([group, other])

        let card = try #require(viewModel.groups.last?.card(for: other.items[0]))
        #expect(card.posterArtworkSize != nil)
        #expect(card.landscapeArtworkSize == viewModel.groups[0].card(for: group.items[0]).landscapeArtworkSize)
    }

    @Test func focusComingBackAfterRowsWereAddedLandsOnThePosterItLeft() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        viewModel.focusMoved(to: .poster(group.items[2].id, group: group.id))
        viewModel.focusMoved(to: nil)

        viewModel.setGroups([group, other])

        #expect(viewModel.posterToComeBack(to: viewModel.groups[0]) == .poster(group.items[2].id, group: group.id))
    }

    @Test func aRowThatChangedIsBroughtUpToDateInPlace() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        let first = viewModel.groups[0]
        let second = viewModel.groups[1]
        let kept = other.items[0]
        let card = second.card(for: kept)
        let gone = second.card(for: other.items[1])
        second.posterFocused(other.items[1].id)
        // Its first item loaded again, with a new name, and a new item after it.
        let renamed = MediaItem(id: kept.id, name: "Renamed", kind: kept.kind)
        let changed = RelatedMediaGroup(id: other.id, title: other.title, items: [renamed, MediaItem.samples[5]])

        viewModel.setGroups([group, changed])

        // The same row, keeping its card for the item still there, given the item as loaded.
        #expect(viewModel.groups[0] === first)
        #expect(viewModel.groups[1] === second)
        #expect(second.group == changed)
        #expect(second.card(for: renamed) === card)
        #expect(card.item.name == "Renamed")
        // The poster focus was on has gone, and so has its card.
        #expect(second.highlightedItem == nil)
        #expect(second.card(for: other.items[1]) !== gone)
    }

    @Test func tellsTheRowFocusCameInto() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        let poster = BrowsingFocus.poster(group.items[0].id, group: group.id)

        // From outside the rows, such as Home's banner, and from another row.
        #expect(viewModel.rowEntered(from: nil, to: poster) == group.id)
        #expect(viewModel.rowEntered(from: .poster(other.items[0].id, group: other.id), to: poster) == group.id)
        // Not along a row, nor onto the open cards or out of the rows.
        #expect(viewModel.rowEntered(from: .poster(group.items[1].id, group: group.id), to: poster) == nil)
        #expect(viewModel.rowEntered(from: poster, to: .platter(group.items[0].id)) == nil)
        #expect(viewModel.rowEntered(from: poster, to: nil) == nil)
    }

    @Test func selectingAPosterOpensItsRowWhileTheBrowsingViewIsStillAtTheRoot() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        let first = viewModel.groups[0]
        viewModel.select(group.items[1], in: first)

        #expect(viewModel.openGroup === first)
        #expect(viewModel.isOpen(first))
        #expect(viewModel.canStepBack)
        #expect(first.highlightedItem == group.items[1].id)
        #expect(first.startsLifted)
        #expect(viewModel.viewState == .root)
    }

    @Test func continueWatchingResumesInsteadOfOpening() {
        let partlyWatched = MediaItem(id: "arrival", name: "Arrival", kind: .movie, userData: UserData(playbackPosition: .seconds(1_800)))
        let continueWatching = RelatedMediaGroup(id: "resume", title: "Continue Watching", items: [partlyWatched], style: .inProgress)
        var played: [(MediaItem.ID, PlaybackStart)] = []
        let viewModel = MediaBrowsingViewModel(groups: [continueWatching]) { played.append(($0.id, $1)); _ = $2 }

        viewModel.select(partlyWatched, in: viewModel.groups[0])

        #expect(played.map(\.0) == ["arrival"])
        #expect(played.map(\.1) == [.resuming])
        #expect(viewModel.openGroup == nil)
    }

    @Test func comingBackFromContinueWatchingOpensItsRowOnTheFullScreenCard() throws {
        let partlyWatched = MediaItem(id: "arrival", name: "Arrival", kind: .movie, userData: UserData(playbackPosition: .seconds(1_800)))
        let continueWatching = RelatedMediaGroup(id: "resume", title: "Continue Watching", items: [partlyWatched], style: .inProgress)
        var showDetails: (() -> Void)?
        let viewModel = MediaBrowsingViewModel(groups: [continueWatching]) { showDetails = $2; _ = ($0, $1) }
        let row = viewModel.groups[0]

        viewModel.select(partlyWatched, in: row)
        let comeBack = try #require(showDetails)
        comeBack()

        #expect(viewModel.openGroup === row)
        #expect(row.highlightedItem == "arrival")
        #expect(row.highlightedCard?.viewState == .root)
        // Still a poster until the row enters the preview, which takes the card straight to full screen.
        #expect(viewModel.viewState == .root)
    }

    @Test func comingBackFromContinueWatchingFetchesTheCardsArtForTheScreen() throws {
        let partlyWatched = MediaItem(id: "arrival", name: "Arrival", kind: .movie, userData: UserData(playbackPosition: .seconds(1_800)))
        let continueWatching = RelatedMediaGroup(id: "resume", title: "Continue Watching", items: [partlyWatched], style: .inProgress)
        var showDetails: (() -> Void)?
        let viewModel = MediaBrowsingViewModel(groups: [continueWatching]) { showDetails = $2; _ = ($0, $1) }
        viewModel.setScreen(scale: 2, size: CGSize(width: 1920, height: 1080))
        let row = viewModel.groups[0]
        let card = row.card(for: partlyWatched)

        viewModel.focusMoved(to: .poster("arrival", group: "resume"))
        viewModel.select(partlyWatched, in: row)
        // The player takes focus, which leaves the row, and its cards fetch the art they rest with.
        viewModel.focusMoved(to: nil)
        #expect(!card.isWarm)
        let comeBack = try #require(showDetails)
        comeBack()

        // Warm, its card fetches its art at the screen's size, not the size it rests at in the row.
        #expect(card.isWarm)
        #expect(card.landscapeArtworkSize == RemoteImageViewModel.requestSize(for: CGSize(width: 1920, height: 1080), scale: 2))
        #expect(card.restingLandscapeArtworkSize != card.landscapeArtworkSize)
    }

    @Test func aCardsActionsPlayFromWhereTheyAsk() throws {
        var played: [(MediaItem.ID, PlaybackStart)] = []
        var showsDetails = false
        let viewModel = MediaBrowsingViewModel(groups: [group]) { played.append(($0.id, $1)); showsDetails = $2 != nil }

        let play = try #require(viewModel.playsFromCards)
        play(group.items[1], .beginning)
        play(group.items[1], .resuming)

        #expect(played.map(\.0) == [group.items[1].id, group.items[1].id])
        #expect(played.map(\.1) == [.beginning, .resuming])
        // It plays from the detail view, which is behind the player already.
        #expect(!showsDetails)
    }

    @Test func cardsShowWhereTheUserGotToInWhatTheyPlayedSinceTheRowsLoaded() {
        let updates = UserDataUpdates()
        let viewModel = MediaBrowsingViewModel(groups: [group], userDataUpdates: updates)
        let item = group.items[0]
        let card = viewModel.groups[0].card(for: item)
        #expect(card.playLabel == "Play")

        updates.update(UserData(playbackPosition: .seconds(600), lastPlayed: .now), for: item.id)

        #expect(card.playLabel == "Resume")
        #expect(card.playStart == .resuming)
    }

    @Test func knowsWhichPostersPlayWhenSelected() {
        let partlyWatched = MediaItem(id: "arrival", name: "Arrival", kind: .movie, userData: UserData(playbackPosition: .seconds(1_800)))
        let continueWatching = RelatedMediaGroup(id: "resume", title: "Continue Watching", items: [partlyWatched], style: .inProgress)
        let viewModel = MediaBrowsingViewModel(groups: [continueWatching, group]) { _, _, _ in }

        #expect(viewModel.itemPlayedOnSelect(at: .poster("arrival", group: "resume")) == partlyWatched)
        #expect(viewModel.itemPlayedOnSelect(at: .poster(group.items[0].id, group: "group")) == nil)
        #expect(viewModel.itemPlayedOnSelect(at: nil) == nil)
        #expect(MediaBrowsingViewModel(groups: [continueWatching]).itemPlayedOnSelect(at: .poster("arrival", group: "resume")) == nil)
    }

    @Test func selectingAMovieBeyondTheServerOpensItsRowOnItAsAnyPosterDoes() {
        let suggestion = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false)
        let row = RelatedMediaGroup(id: "recommendation", title: "Because You Watched Arrival", items: [group.items[0], suggestion])
        var played = 0
        let viewModel = MediaBrowsingViewModel(groups: [row], onPlay: { _, _, _ in played += 1 })
        viewModel.focusMoved(to: .poster("seerr-movie-3", group: "recommendation"))

        viewModel.select(suggestion, in: viewModel.groups[0])

        #expect(viewModel.openGroup === viewModel.groups[0])
        #expect(viewModel.groups[0].highlightedItem == "seerr-movie-3")
        #expect(viewModel.canStepBack)
        #expect(played == 0)
    }

    @Test func aMovieBeyondTheServersCardHasRequestInPlaceOfACardsActions() {
        let suggestion = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false)
        let row = RelatedMediaGroup(id: "recommendation", title: "Because You Watched Arrival", items: [group.items[0], suggestion])
        let viewModel = MediaBrowsingViewModel(groups: [row])

        #expect(!viewModel.groups[0].isRequestable(at: 0))
        #expect(viewModel.groups[0].isRequestable(at: 1))
    }

    @Test func aMovieBeyondTheServerNeverPlaysAsItsSelected() {
        let suggestion = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false)
        let inProgress = RelatedMediaGroup(id: "resume", title: "Continue Watching", items: [suggestion], style: .inProgress)
        var played = 0
        let viewModel = MediaBrowsingViewModel(groups: [inProgress], onPlay: { _, _, _ in played += 1 })

        #expect(viewModel.itemPlayedOnSelect(at: .poster("seerr-movie-3", group: "resume")) == nil)
        viewModel.select(suggestion, in: viewModel.groups[0])
        #expect(played == 0)
        #expect(viewModel.openGroup === viewModel.groups[0])
    }

    @Test func playsNothingWithoutAWayToPlay() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        #expect(viewModel.playsFromCards == nil)
    }

    @Test func ignoresASelectionWhileARowIsOpen() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        let first = viewModel.groups[0]
        viewModel.select(group.items[1], in: first)
        viewModel.select(group.items[2], in: first)

        #expect(first.highlightedItem == group.items[1].id)
    }

    @Test func focusMovingToAnotherRowClearsTheOneItLeft() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        viewModel.focusMoved(to: .poster(group.items[0].id, group: group.id))
        viewModel.focusMoved(to: .poster(other.items[0].id, group: other.id))

        #expect(viewModel.groups[0].highlightedItem == nil)
        #expect(viewModel.groups[1].highlightedItem == other.items[0].id)
    }

    @Test func theCardFocusIsOnIsTheFocusedPostersForTheBackdrop() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        let focus = BrowsingFocus.poster(other.items[1].id, group: other.id)
        viewModel.focusMoved(to: focus)

        #expect(viewModel.card(at: focus)?.item == other.items[1])
        #expect(viewModel.card(at: focus)?.isWarm == true)
    }

    @Test func theOpenRowsPlatterIsTheCardFocusIsOn() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        viewModel.select(group.items[1], in: viewModel.groups[0])

        #expect(viewModel.card(at: .platter(group.items[1].id))?.item == group.items[1])
    }

    @Test func nothingButAPosterOrPlatterHasACardForTheBackdrop() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        viewModel.focusMoved(to: .poster(group.items[0].id, group: group.id))

        #expect(viewModel.card(at: .detail(group.items[0].id)) == nil)
        #expect(viewModel.card(at: nil) == nil)
    }

    @Test func focusComingDownIntoTheFirstRowFromTheHeaderScrollsToIt() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])

        #expect(viewModel.scrollsToFirstRow(from: nil, to: .poster(group.items[1].id, group: group.id)))
    }

    @Test func focusComingIntoAnotherRowLeavesTheScrollingToTVOS() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])

        #expect(!viewModel.scrollsToFirstRow(from: nil, to: .poster(other.items[0].id, group: other.id)))
        #expect(!viewModel.scrollsToFirstRow(from: .poster(group.items[0].id, group: group.id), to: .poster(other.items[0].id, group: other.id)))
    }

    @Test func focusComingUpFromTheNextRowScrollsTheFirstRowToWhereItRests() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        _ = viewModel.scrollsToFirstRow(from: nil, to: .poster(group.items[0].id, group: group.id))

        #expect(viewModel.scrollsToFirstRow(from: .poster(other.items[0].id, group: other.id), to: .poster(group.items[0].id, group: group.id)))
        // Not moving along the first row.
        #expect(!viewModel.scrollsToFirstRow(from: .poster(group.items[0].id, group: group.id), to: .poster(group.items[1].id, group: group.id)))
    }

    @Test func comingBackIntoTheFirstRowOnceThePageHasLeftItsTopLeavesTheScrollingToTVOS() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        let firstRow = BrowsingFocus.poster(group.items[0].id, group: group.id)
        _ = viewModel.scrollsToFirstRow(from: nil, to: firstRow)

        // From the sidebar, say, with the page scrolled down already.
        #expect(!viewModel.scrollsToFirstRow(from: nil, to: firstRow))
    }

    @Test func comingDownAgainAfterGoingBackUpToTheHeaderScrollsToTheFirstRowAgain() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        let firstRow = BrowsingFocus.poster(group.items[0].id, group: group.id)
        _ = viewModel.scrollsToFirstRow(from: nil, to: firstRow)

        viewModel.scrolledToTop()

        #expect(viewModel.scrollsToFirstRow(from: nil, to: firstRow))
    }

    @Test func focusComingIntoATop10OrACollectionsRowScrollsItsPostersToTheMiddle() {
        let ranked = RelatedMediaGroup(id: "ranked", title: "Top 10", items: Array(MediaItem.samples.prefix(3)), style: .ranked)
        let collection = RelatedMediaGroup(id: "collection", title: "Collection", items: Array(MediaItem.samples.suffix(2)), style: .collection(MediaItem.samples[0]))
        let viewModel = MediaBrowsingViewModel(groups: [group, ranked, collection, other])

        // Down into each, and up into each from below.
        #expect(viewModel.specialSectionEntered(from: .poster(group.items[0].id, group: group.id), to: .poster(ranked.items[0].id, group: ranked.id)) == ranked.id)
        #expect(viewModel.specialSectionEntered(from: .poster(ranked.items[0].id, group: ranked.id), to: .poster(collection.items[0].id, group: collection.id)) == collection.id)
        #expect(viewModel.specialSectionEntered(from: .poster(other.items[0].id, group: other.id), to: .poster(collection.items[1].id, group: collection.id)) == collection.id)
        // From outside the rows, such as the header.
        #expect(viewModel.specialSectionEntered(from: nil, to: .poster(ranked.items[1].id, group: ranked.id)) == ranked.id)
        // Not along the row, nor into another row.
        #expect(viewModel.specialSectionEntered(from: .poster(ranked.items[0].id, group: ranked.id), to: .poster(ranked.items[1].id, group: ranked.id)) == nil)
        #expect(viewModel.specialSectionEntered(from: .poster(collection.items[0].id, group: collection.id), to: .poster(other.items[0].id, group: other.id)) == nil)
    }

    @Test func aViewOfNoHeightGoesToTheScreensMiddleByTheScrollViewsFrame() {
        // Home's at 1080p, measured in the simulator: inside the safe area and under the sidebar's pill.
        let home = BrowsingScrollSpan(frame: CGRect(x: 80, y: 120, width: 1760, height: 900), screenHeight: 1080)
        #expect(abs(home.screenMiddle.y - 420.0 / 900) < 0.0001)
        // A frame the screen's own size, centered.
        #expect(BrowsingScrollSpan(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), screenHeight: 1080).screenMiddle.y == 0.5)
        // Until both are known, its middle.
        #expect(BrowsingScrollSpan().screenMiddle == .center)
        // Never past the frame's edges.
        #expect(BrowsingScrollSpan(frame: CGRect(x: 0, y: 600, width: 1920, height: 300), screenHeight: 1080).screenMiddle.y == 0)
    }

    @Test func comingBackFromTheNextRowLandsOnThePosterFocusLeft() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        let (first, second) = (viewModel.groups[0], viewModel.groups[1])
        viewModel.focusMoved(to: .poster(group.items[2].id, group: group.id))

        viewModel.focusMoved(to: .poster(other.items[0].id, group: other.id))

        #expect(viewModel.posterToComeBack(to: first) == .poster(group.items[2].id, group: group.id))
        #expect(viewModel.posterToComeBack(to: second) == nil)
    }

    @Test func movingOnFromTheNextRowForgetsThePosterLeftBefore() {
        let third = RelatedMediaGroup(id: "third", title: "Third", items: Array(MediaItem.samples.prefix(2)))
        let viewModel = MediaBrowsingViewModel(groups: [group, other, third])
        viewModel.focusMoved(to: .poster(group.items[2].id, group: group.id))
        viewModel.focusMoved(to: .poster(other.items[1].id, group: other.id))

        viewModel.focusMoved(to: .poster(third.items[0].id, group: third.id))

        #expect(viewModel.posterToComeBack(to: viewModel.groups[0]) == nil)
        #expect(viewModel.posterToComeBack(to: viewModel.groups[1]) == .poster(other.items[1].id, group: other.id))
    }

    @Test func movingAlongTheNextRowKeepsThePosterLeftBehind() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        viewModel.focusMoved(to: .poster(group.items[2].id, group: group.id))
        viewModel.focusMoved(to: .poster(other.items[0].id, group: other.id))

        viewModel.focusMoved(to: .poster(other.items[1].id, group: other.id))

        #expect(viewModel.posterToComeBack(to: viewModel.groups[0]) == .poster(group.items[2].id, group: group.id))
    }

    @Test func comingBackDownFromAboveTheRowsLandsOnThePosterFocusLeft() {
        let viewModel = MediaBrowsingViewModel(groups: [group, other])
        viewModel.focusMoved(to: .poster(group.items[1].id, group: group.id))

        // Up into Home's banner, say.
        viewModel.focusMoved(to: nil)

        #expect(viewModel.posterToComeBack(to: viewModel.groups[0]) == .poster(group.items[1].id, group: group.id))
    }

    @Test func focusLeavingThePostersClearsTheHighlight() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        viewModel.focusMoved(to: .poster(group.items[0].id, group: group.id))
        viewModel.focusMoved(to: nil)

        #expect(viewModel.groups[0].highlightedItem == nil)
    }

    @Test func anOpenRowKeepsItsHighlightWhenFocusGoesToTheSidebar() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        viewModel.select(group.items[0], in: viewModel.groups[0])
        viewModel.focusMoved(to: nil)

        #expect(viewModel.groups[0].highlightedItem == group.items[0].id)
    }

    @Test func focusFallsBackToThePosterTheOpenRowIsOn() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        #expect(viewModel.posterToReturnTo == nil)

        viewModel.select(group.items[2], in: viewModel.groups[0])
        #expect(viewModel.posterToReturnTo == .poster(group.items[2].id, group: group.id))
    }

    @Test func thePostersStayFocusableUntilTheCardsTakeFocus() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        viewModel.select(group.items[0], in: viewModel.groups[0])
        #expect(viewModel.cardsHoldFocus == false)

        viewModel.groups[0].focusIsOnCards = true
        #expect(viewModel.cardsHoldFocus)
    }

    @Test func closesAnOpenRowAtOnceAsAnotherSectionIsChosen() {
        let viewModel = MediaBrowsingViewModel(groups: [group])
        let row = viewModel.groups[0]
        // Its row open on a full-screen card.
        viewModel.openOnFullScreenCard(group.items[1].id, in: row)

        viewModel.closeAtOnce()

        #expect(viewModel.openGroup == nil)
        #expect(!viewModel.canStepBack)
        #expect(viewModel.viewState == .root)
        #expect(row.highlightedCard?.viewState != .root)
        #expect(!row.startsLifted)
        #expect(!row.focusIsOnCards)
        // Focus coming back into the row lands on the poster it opened on.
        #expect(viewModel.posterToComeBack(to: row) == .poster(group.items[1].id, group: row.id))
    }
}
