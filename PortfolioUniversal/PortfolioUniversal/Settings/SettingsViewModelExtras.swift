import PortfolioSharedUI

/// How iPhone, iPad and Mac lay out the shared Settings menus, as the system's own settings lists: each
/// menu's page headed by its icon and what it's for, rows with icons where they help, and each row's
/// description as a line under it or its section's footer. On a Mac, the top-level menus are a sidebar,
/// and the rest open over the one chosen there.
extension SettingsViewModel {
    // MARK: Pages

    /// What heads a menu's page, above its rows, as iPhone's and Mac's Settings head theirs: its icon and
    /// title for a top-level menu or one with a picture of its own (a server's, Seerr's or someone's), and
    /// what it's for. About is headed by Portfolio's own icon. The first menu has none (mine).
    func header(of menu: SettingsMenu) -> PageHeader? {
        // The open profile heads Accounts & Profiles itself (`SettingsProfileHeaderView`).
        guard menu.id != .root, !menu.rows.contains(where: \.isProfile) else { return nil }
        if menu.id == .about {
            return PageHeader(icon: .portfolio, title: "Portfolio", summary: menu.summary)
        }
        let icon: SettingsIcon? = if topLevelMenus.contains(menu.id) {
            .symbol(Self.symbol(of: menu.tile))
        } else {
            SettingsIcon(picture: menu.tile, isPerson: Self.isAboutSomeone(menu.id))
        }
        guard icon != nil || menu.summary != nil else { return nil }
        return PageHeader(icon: icon, title: icon == nil ? nil : menu.title, summary: menu.summary)
    }

    /// The icon beside a row: a top-level menu's symbol on its color, as the system's Settings lists its
    /// own; the picture a row has of its own, such as one someone could choose; else the picture of the
    /// menu it opens, a server's icon or someone's picture (mine).
    func icon(of row: SettingsMenu.Row, in menu: SettingsMenu) -> SettingsIcon? {
        if let tile = row.tile {
            return SettingsIcon(tile, isPerson: Self.isAboutSomeone(menu.id))
        }
        guard let opens = row.opens else { return nil }
        let opened = self.menu(opens).tile
        if menu.id == .root {
            return .symbol(Self.symbol(of: opened))
        }
        return SettingsIcon(picture: opened, isPerson: Self.isAboutSomeone(opens))
    }

    /// The line under a row: its description, unless its section's footer says it, or it opens a page,
    /// which says what it's for. On a Mac, a button's description leads its row, the button at its end
    /// (`describesBesideButton(_:)`).
    func subtitle(of row: SettingsMenu.Row, in section: SettingsMenu.Section, of menu: SettingsMenu) -> String? {
        guard section.rows.count > 1 || Self.describesBesideButton(row), isDescribedInPlace(row, in: menu) else { return nil }
        return row.description
    }

    /// Under a section: the description of its one row, as the system's Settings explains a lone switch
    /// or button, but a Mac's button (`describesBesideButton(_:)`).
    func footer(of section: SettingsMenu.Section, in menu: SettingsMenu) -> String? {
        guard section.rows.count == 1, let row = section.rows.first, !Self.describesBesideButton(row),
              isDescribedInPlace(row, in: menu) else { return nil }
        return row.description
    }

    /// Whether a row's description leads it, beside its button: on a Mac, a button's, as System Settings
    /// lays out a button beside what it does. Left to its section's footer, a lone button, such as
    /// Seerr's Sign Out and Disconnect Seerr, sat at the end of a row with nothing before it (the
    /// owner's ask: "the entire leading portion is empty").
    static func describesBesideButton(_ row: SettingsMenu.Row) -> Bool {
        #if os(macOS)
        switch row.kind {
        case .action, .destructive: true
        default: false
        }
        #else
        false
        #endif
    }

    /// The page a row opens: the menu it opens, or for Seerr's Address, the page of its address and
    /// port (the owner's ask), where the TV asks for it in an alert.
    func page(openedBy row: SettingsMenu.Row, in menu: SettingsMenu) -> SettingsMenu.ID? {
        if case .seerr(let account) = menu.id, row.id == "address" { return .seerrAddress(account) }
        return row.opens
    }

    // MARK: A Mac's sidebar

    /// The top-level menu showing in a Mac's Settings window: the first on the path. Choosing another
    /// starts the path over from it, which loads what it lists.
    var shownTopLevelMenu: SettingsMenu.ID? {
        get { path.first }
        set {
            guard newValue != path.first else { return }
            // Through an empty path, so the menu is opened rather than swapped in, and loads.
            path = []
            if let newValue { path = [newValue] }
        }
    }

    /// The menus opened over the top-level one showing in a Mac's Settings window.
    var menusOverTopLevel: [SettingsMenu.ID] {
        get { Array(path.dropFirst()) }
        set { path = Array(path.prefix(1)) + newValue }
    }

    /// Shows the first top-level menu, if none is: a Mac's Settings window always shows one.
    func showFirstTopLevelMenu() {
        if path.isEmpty { shownTopLevelMenu = topLevelMenus.first }
    }

    // MARK: Closing

    /// Called as iPhone's and iPad's Settings sheet goes: it opens on the first menu next time, and
    /// nothing it was asking is left waiting.
    func closed() {
        path = []
        confirmation = nil
        textEdit = nil
        adding = nil
        seerrSignIn = nil
    }

    // MARK: Helpers

    /// What heads a menu's page.
    struct PageHeader: Equatable {
        let icon: SettingsIcon?
        let title: String?
        let summary: String?
    }

    /// The menus the first lists, which a Mac's Settings window lists in its sidebar.
    private var topLevelMenus: [SettingsMenu.ID] {
        menu(.root).rows.compactMap(\.opens)
    }

    /// Whether a menu is about someone, so its pictures are drawn as people's are, in circles.
    private static func isAboutSomeone(_ menu: SettingsMenu.ID) -> Bool {
        switch menu {
        case .picture: true
        default: false
        }
    }

    /// Whether a row's description is shown with it: not a row that opens a page, which has it, or one
    /// that only shows a value.
    private func isDescribedInPlace(_ row: SettingsMenu.Row, in menu: SettingsMenu) -> Bool {
        guard page(openedBy: row, in: menu) == nil else { return false }
        return switch row.kind {
        case .submenu, .info: false
        default: row.description != nil
        }
    }

    /// The symbol a tile is, or stands in for until its picture loads.
    private static func symbol(of tile: SettingsMenu.Tile) -> String {
        switch tile {
        case .symbol(let symbol), .image(_, let symbol): symbol
        case .profilePicture: "person.crop.circle"
        }
    }
}

private extension SettingsMenu.Row {
    /// Whether it's someone drawn large.
    var isProfile: Bool {
        if case .profile = kind { true } else { false }
    }
}
