import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// Request from a poster's plus or an expanded card, against a Seerr made believe, which offers an
/// admin's choices and turns down the 4K version.
@MainActor
struct CardRequestViewModelTests {
    let profile: CurrentProfileViewModel = {
        let profile = CurrentProfileViewModel.preview()
        profile.movieRequests.useSampleRequests()
        return profile
    }()

    /// A sample movie beyond the server, not asked for yet.
    var suggestion: MediaItem {
        RelatedMediaGroup.sampleWithSuggestions.items.first { !$0.isOnServer }!
    }

    func makeCard() -> MediaCardViewModel {
        MediaCardViewModel(item: suggestion, requestUpdates: profile.movieRequests.updates)
    }

    /// The plus pressed, once its choices are open or it has asked.
    func press(_ request: CardRequestViewModel) async {
        request.start { profile.makeMovieRequest(for: $0) }
        await waitUntil { request.options != nil || !request.isAsking }
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func thePlusOpensRequestsChoicesWithoutAsking() async throws {
        let card = makeCard()
        let request = CardRequestViewModel(card: card)

        await press(request)

        let options = try #require(request.options)
        #expect(options.menu.sections.map(\.header) == ["Version", "Advanced"])
        #expect(request.isActive)
        #expect(card.requestIndicator == .requestable)
    }

    @Test func closingItsChoicesAsksNothingAndLetsGoOfTheRequest() async throws {
        let card = makeCard()
        let request = CardRequestViewModel(card: card)
        await press(request)

        request.closeOptions()

        #expect(request.request == nil)
        #expect(!request.isActive)
        #expect(card.requestIndicator == .requestable)
    }

    @Test func requestingAsksThenLetsGoOfTheRequest() async throws {
        let card = makeCard()
        let request = CardRequestViewModel(card: card)
        await press(request)
        let options = try #require(request.options)

        options.choose(options.requestButton)
        await waitUntil { !request.isAsking }
        request.releaseIfDone()

        #expect(request.request == nil)
        #expect(card.requestIndicator == .requested)
    }

    @Test func whyItCouldntAskShowsUntilDismissed() async throws {
        let card = makeCard()
        let request = CardRequestViewModel(card: card)
        await press(request)
        let options = try #require(request.options)
        let fourK = try #require(options.menu.sections.flatMap(\.items).first { $0.id == "4k" })
        options.choose(fourK)

        options.choose(options.requestButton)
        await waitUntil { !request.isAsking }
        request.releaseIfDone()

        #expect(request.failure != nil)
        #expect(request.isActive)
        #expect(request.failureTitle.isEmpty == false)

        request.dismissFailure()

        #expect(request.request == nil)
    }

    @Test func pressingAgainKeepsTheSameRequest() async throws {
        let request = CardRequestViewModel(card: makeCard())
        await press(request)
        let made = request.request

        request.start { _ in Issue.record("Made another"); return nil }

        #expect(request.request === made)
        #expect(request.options != nil)
    }
}
