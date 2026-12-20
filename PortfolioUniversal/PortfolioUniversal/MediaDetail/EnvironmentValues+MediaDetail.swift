import PortfolioShared
import SwiftUI

extension EnvironmentValues {
    /// The open profile's own settings, such as its ratings, which an item's page rates it in.
    @Entry var profilePreferences: ProfilePreferences?
    /// The page's space, held through a bar coming and going (`PageSpace.updated(to:)`), which its top
    /// sizes its art from (`PageSpace.backdropHeight`); nil where it isn't measured, as outside a page.
    @Entry var pageSpace: PageSpace?
    /// How the page came in over the art it was opened from, as from Home's banner, if it did: its art
    /// there at once, where the banner's was, its details moving down from where the banner's were, and
    /// the rest fading in over it (`DetailHeaderView`).
    @Entry var pageArrival: PageArrival?
    /// Whether the page, come in over the art it was opened from, is going back to it as it came: the
    /// rest fading out over the art, its details moving back up to where the banner's are
    /// (`MainNavigationViewModel.goBack(from:in:)`).
    @Entry var pageIsLeaving = false
}
