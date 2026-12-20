import PortfolioSharedPlaybackEngine

/// One of the player's menus, as the system player's are: sections, each under a header if it has one,
/// of choices, toggles and submenus. A submenu opens in its menu's place, under its title. Request's
/// choices on a movie's page are drawn as one too (`MovieRequestOptionsViewModel`), which decides itself
/// what choosing does, with Request as a button at the panel's bottom (`Item.Kind.button`).
public struct PlayerMenu: Identifiable {
    /// Unique among the player's menus and their submenus.
    public let id: String
    /// What it's called: the header a submenu opens under.
    public let title: String
    public let sections: [Section]

    public struct Section: Identifiable {
        public let id: String
        public let header: String?
        public let items: [Item]
    }

    public struct Item: Identifiable {
        public enum Kind {
            /// One of a section's choices, checked when it's the one chosen. Choosing it closes the menu.
            case choice(isChosen: Bool)
            /// On or off, checked while on. The menu stays open.
            case toggle(isOn: Bool)
            /// Opens a submenu in the menu's place.
            case submenu(PlayerMenu)
            /// A button below a panel's sections rather than one of them, such as Request under its
            /// choices: it does what it does, whichever of the panel's menus is open. The player's menus
            /// have none.
            case button
        }

        /// Unique within its menu.
        public let id: String
        public let title: String
        /// What's chosen in a submenu, under its title.
        public let detail: String?
        public let kind: Kind
        /// How subtitles would look with this chosen, to show while it has focus.
        public let captionStyle: CaptionStyle?
        /// Whether it can be chosen and take focus: a season of a show asked for already can't, nor
        /// Request with no season chosen.
        public let isEnabled: Bool
        /// A search, such as Find Subtitles: a submenu like any other on a TV, which opens in its menu's
        /// place, but a sheet of its own where one suits it better, on an iPhone, iPad or Mac
        /// (`PlayerViewModel.subtitleSearch`).
        public let isSearch: Bool
        /// What choosing it does. A submenu's runs as it opens, such as a search starting.
        let action: @MainActor () -> Void

        init(
            id: String,
            title: String,
            detail: String? = nil,
            kind: Kind,
            captionStyle: CaptionStyle? = nil,
            isEnabled: Bool = true,
            isSearch: Bool = false,
            action: @escaping @MainActor () -> Void = {}
        ) {
            self.id = id
            self.title = title
            self.detail = detail
            self.kind = kind
            self.captionStyle = captionStyle
            self.isEnabled = isEnabled
            self.isSearch = isSearch
            self.action = action
        }

        /// Whether it shows a check.
        public var isChecked: Bool {
            switch kind {
            case .choice(let isChosen): isChosen
            case .toggle(let isOn): isOn
            case .submenu, .button: false
            }
        }

        /// Whether it's the choice made among its section's.
        var isChosen: Bool {
            if case .choice(true) = kind { true } else { false }
        }

        public var submenu: PlayerMenu? {
            if case .submenu(let menu) = kind { menu } else { nil }
        }
    }

    /// The item focus starts on as it opens: as a submenu, the choice made, else the first that can take
    /// focus. A toggle on isn't a choice: a submenu of settings, such as Video Playback, opens on its
    /// first.
    func firstFocus(asSubmenu: Bool) -> Item.ID? {
        let items = sections.flatMap(\.items).filter(\.isEnabled)
        if asSubmenu, let chosen = items.first(where: \.isChosen) { return chosen.id }
        return items.first?.id
    }
}
