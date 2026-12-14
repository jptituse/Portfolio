import SwiftUI
@testable import PortfolioUniversal
import Testing

/// Home's measured space, which holds its top and bottom insets while Home's whole height stays the
/// same, so the featured item doesn't jump as a bar comes and goes.
@MainActor
struct HomeViewSpaceTests {
    typealias Space = HomeView.Space

    private let open = Space(size: CGSize(width: 669, height: 857), insets: EdgeInsets(top: 74, leading: 0, bottom: 20, trailing: 0))

    @Test func takesTheFirstMeasurement() {
        #expect(Space().updated(to: open) == open)
    }

    @Test func holdsItsInsetsWhileItsHeightStaysTheSame() {
        // A 49-point bar at the bottom, as the sidebar opens over Home.
        let barred = Space(size: CGSize(width: 669, height: 808), insets: EdgeInsets(top: 74, leading: 0, bottom: 69, trailing: 0))
        #expect(open.updated(to: barred) == open)
    }

    @Test func followsItsSidesAsTheyChange() {
        // The sidebar taking room at Home's leading side.
        let narrowed = Space(size: CGSize(width: 349, height: 857), insets: EdgeInsets(top: 74, leading: 320, bottom: 20, trailing: 0))
        #expect(open.updated(to: narrowed) == narrowed)
    }

    @Test func measuresAfreshAsItsHeightChanges() {
        // Turned on its side.
        let turned = Space(size: CGSize(width: 900, height: 600), insets: EdgeInsets(top: 50, leading: 0, bottom: 20, trailing: 0))
        #expect(open.updated(to: turned) == turned)
    }
}
