import PortfolioShared
import Testing

@testable import PortfolioSharedUI

/// What a movie beyond the server's Request says, and whether it can be pressed, as asking for it goes on.
struct MovieRequestActionsTests {
    func actions(_ status: MediaRequest.Status?, isRequesting: Bool = false) -> MovieRequestActions {
        MovieRequestActions(status: status, kind: .movie, serverName: "Living Room", isRequesting: isRequesting)
    }

    @Test func namesTheServerWhileItCanBeAskedFor() {
        for status: MediaRequest.Status in [.notRequested, .declined] {
            let actions = actions(status)
            #expect(actions.title == "Request for Living Room")
            #expect(actions.indicator == .requestable)
            #expect(actions.isEnabled)
        }
    }

    @Test func keepsFocusWhileItsBeingAskedFor() {
        let actions = actions(.notRequested, isRequesting: true)
        #expect(actions.title == "Requesting…")
        #expect(actions.isEnabled)
    }

    @Test func saysRequestedWithNothingToPressUntilItsThere() {
        let underway: [(MediaRequest.Status, MediaRequestIndicator)] = [
            (.requested, .requested),
            (.approved, .approved(progress: 0)),
            (.downloading(progress: 0.4), .approved(progress: 0.4)),
        ]
        for (status, indicator) in underway {
            let actions = actions(status)
            #expect(actions.title == "Requested")
            #expect(actions.indicator == indicator)
            #expect(!actions.isEnabled)
        }
    }

    @Test func saysItsAvailableOnceItsThere() {
        let actions = actions(.available)
        #expect(actions.title == "Available")
        #expect(actions.indicator == nil)
        #expect(actions.symbol == "checkmark.circle")
    }

    @Test func saysRequestUntilSeerrHasSaid() {
        let actions = actions(nil)
        #expect(actions.title == "Request")
        #expect(actions.isEnabled)
    }

    // MARK: A show

    @Test func asksForMoreOfAShowWithSeasonsLeft() {
        // Some of it there or asked for, with seasons still to ask for, as its page knows.
        for status: MediaRequest.Status in [.partiallyAvailable, .requested, .approved, .downloading(progress: 0.5)] {
            let actions = MovieRequestActions(status: status, kind: .series, serverName: "Living Room", canRequestMore: true)
            #expect(actions.title == "Request More")
            #expect(actions.indicator == .requestable)
            #expect(actions.isEnabled)
        }
        // None of it asked for yet.
        #expect(MovieRequestActions(status: .notRequested, kind: .series, serverName: "Living Room", canRequestMore: true).title == "Request for Living Room")
    }

    @Test func saysWhereAskingForAShowHasGotToWithNothingLeft() {
        let requested = MovieRequestActions(status: .requested, kind: .series, serverName: "Living Room", canRequestMore: false)
        #expect(requested.title == "Requested")
        #expect(requested.indicator == .requested)
        #expect(!requested.isEnabled)
        // Some of it there, the rest asked for long since.
        let partly = MovieRequestActions(status: .partiallyAvailable, kind: .series, serverName: "Living Room", canRequestMore: false)
        #expect(partly.title == "Available")
        #expect(partly.indicator == nil)
        #expect(partly.isEnabled)
    }

    @Test func asksForMoreOfAShowSomeOfWhichIsThereOnItsPlatter() {
        // Its platter doesn't know its seasons: some of it there, the rest can be asked for, as its
        // poster says.
        let platter = MovieRequestActions(status: .partiallyAvailable, kind: .series, serverName: "Living Room")
        #expect(platter.title == "Request More")
        #expect(platter.indicator == .requestable)
        #expect(platter.isEnabled)
        let requested = MovieRequestActions(status: .requested, kind: .series, serverName: "Living Room")
        #expect(requested.title == "Requested")
        #expect(!requested.isEnabled)
    }
}
