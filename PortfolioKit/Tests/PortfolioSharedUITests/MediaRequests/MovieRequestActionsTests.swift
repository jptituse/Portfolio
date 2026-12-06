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
}
