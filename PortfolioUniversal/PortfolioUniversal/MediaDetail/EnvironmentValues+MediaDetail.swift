import PortfolioShared
import SwiftUI

extension EnvironmentValues {
    /// The open profile's own settings, such as its ratings, which an item's page rates it in.
    @Entry var profilePreferences: ProfilePreferences?
}
