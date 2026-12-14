import Foundation
import Observation
import PortfolioShared

/// The profile's own rating of an item, half a star to 5 in halves, kept on this device
/// (`ProfilePreferences.ratings`), as its page's star menu offers it: each rating it can give, which it
/// gave, and taking it back.
@MainActor
@Observable
final class MediaDetailRatingViewModel {
    let item: MediaItem
    let preferences: ProfilePreferences

    init(item: MediaItem, preferences: ProfilePreferences) {
        self.item = item
        self.preferences = preferences
    }

    /// A rating the menu offers: "4.5 Stars".
    struct Option: Identifiable, Hashable {
        /// How many half stars: 1 to 10.
        let halves: Int
        let title: String
        /// A whole star, or half of one for a rating ending in a half.
        let symbol: String
        var id: Int { halves }
    }

    /// Every rating, 5 stars first, down to half a star.
    static let options: [Option] = (1...halvesInFive).reversed().map { halves in
        Option(
            halves: halves,
            title: title(forHalves: halves),
            symbol: halves.isMultiple(of: 2) ? "star.fill" : "star.leadinghalf.filled"
        )
    }

    /// The rating given, in half stars, or nil if there's none. Choosing one rates the item.
    var halves: Int? {
        get { preferences.rating(of: item).map { Int(($0 * 2).rounded()) } }
        set { preferences.rate(item, stars: newValue.map { Double($0) / 2 }) }
    }

    var isRated: Bool { halves != nil }

    /// The star the menu is drawn as: filled once the item is rated.
    var symbol: String { isRated ? "star.fill" : "star" }

    /// What the star says to accessibility and its tooltip: "Your Rating: 4.5 Stars", or "Rate".
    var title: String {
        halves.map { String(localized: "Your Rating: \(Self.title(forHalves: $0))") } ?? String(localized: "Rate")
    }

    /// Takes the rating back.
    func clear() {
        halves = nil
    }

    /// "4.5 Stars", "1 Star", or "Half a Star".
    static func title(forHalves halves: Int) -> String {
        switch halves {
        case 1: String(localized: "Half a Star")
        case 2: String(localized: "1 Star")
        default: String(localized: "\((Double(halves) / 2).formatted()) Stars")
        }
    }

    /// Five stars, in halves.
    static let halvesInFive = 10
}
