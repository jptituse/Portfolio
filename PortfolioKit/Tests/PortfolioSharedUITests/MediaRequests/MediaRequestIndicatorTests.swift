import PortfolioShared
import Testing

@testable import PortfolioSharedUI

#if canImport(UIKit)
import UIKit
#endif

/// What the corner of a poster beyond the server, and its page's Request button, draw of asking for it.
struct MediaRequestIndicatorTests {
    @Test(arguments: [
        (MediaRequest.Status.notRequested, "plus.circle"),
        (.declined, "plus.circle"),
        (.requested, "binoculars.circle"),
    ])
    func drawsASymbolUntilItsApproved(_ status: MediaRequest.Status, symbol: String) throws {
        let indicator = try #require(MediaRequestIndicator(status, kind: .movie))

        #expect(indicator.symbolName == symbol)
    }

    @Test(arguments: [MediaRequest.Status.approved, .downloading(progress: 0.4)])
    func drawsTheRingOnceApproved(_ status: MediaRequest.Status) throws {
        let indicator = try #require(MediaRequestIndicator(status, kind: .movie))

        #expect(indicator.symbolName == nil)
    }

    @Test(arguments: [
        (MediaRequestIndicator.requestable, "plus"),
        (.requested, "binoculars"),
    ])
    func drawsAPlainSymbolOnAPostersGlass(_ indicator: MediaRequestIndicator, symbol: String) {
        #expect(indicator.posterSymbolName == symbol)
    }

    @Test func drawsTheRingOnAPostersGlassOnceApproved() {
        #expect(MediaRequestIndicator.approved(progress: 0.4).posterSymbolName == nil)
    }

    #if canImport(UIKit)
    /// All are tvOS's from 17, by SF Symbols' own availability: a name it doesn't have draws nothing.
    @Test(arguments: [MediaRequestIndicator.requestable, .requested])
    func drawsSymbolsTheSystemHas(_ indicator: MediaRequestIndicator) throws {
        let name = try #require(indicator.symbolName)
        let posterName = try #require(indicator.posterSymbolName)

        #expect(UIImage(systemName: name) != nil)
        #expect(UIImage(systemName: posterName) != nil)
    }
    #endif
}
