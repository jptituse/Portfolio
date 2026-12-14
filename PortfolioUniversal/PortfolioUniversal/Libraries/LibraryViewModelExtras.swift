import PortfolioShared
import PortfolioSharedUI

extension LibraryViewModel {
    /// Shows `sidebarItem`'s items at once, as a list picked from the library's filters or the View menu,
    /// loading the first posters of the lists beside it ahead, where the next pick may well go, as the TV
    /// does as focus moves along its sidebar.
    func showList(_ sidebarItem: LibrarySidebarItem) {
        sidebarItemFocused(sidebarItem)
        sidebarItemSelected(sidebarItem)
    }
}
