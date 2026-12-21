import Foundation
import PortfolioShared

/// A menu in Settings: its rows under their headers, and the icon and description shown beside it.
/// `SettingsViewModel` builds each as it is now, so its values are always current.
public struct SettingsMenu: Identifiable {
    public let id: ID
    public let title: String
    /// What's drawn large beside the menu.
    public let tile: Tile
    /// What the menu is for, shown beside it while no row with a description of its own has focus.
    public let summary: String?
    public let sections: [Section]
    /// Who the menu credits under its rows, such as TMDb in About.
    public let credit: Credit?

    init(id: ID, title: String, tile: Tile, summary: String? = nil, sections: [Section], credit: Credit? = nil) {
        self.id = id
        self.title = title
        self.tile = tile
        self.summary = summary
        self.sections = sections
        self.credit = credit
    }

    /// Someone credited under a menu's rows, as their terms ask: their logo, drawn small, and a notice.
    public struct Credit: Hashable, Sendable {
        /// The logo's image in the app's asset catalog.
        public let logo: String
        /// Who the logo stands for, for accessibility.
        public let name: String
        public let notice: String
    }

    /// What's drawn large beside a menu, or beside a row with focus that has one of its own. Each is
    /// drawn as it is, fitted to the same largest size: a symbol on its own, as the system draws them,
    /// with nothing behind it.
    public enum Tile: Hashable {
        case symbol(String)
        /// An image, such as a server's icon or someone's picture, once it's loaded, else the symbol.
        case image(URL?, placeholder: String)
        /// One of the pictures someone can choose.
        case profilePicture(ProfilePicture)
    }

    /// Every row, in order, each section's header button before its rows.
    public var rows: [Row] { sections.flatMap { section in (section.accessory.map { [$0] } ?? []) + section.rows } }

    public func row(_ id: Row.ID) -> Row? {
        rows.first { $0.id == id }
    }

    /// Whether any row can be selected. Without one, its rows that only show something take focus, so
    /// there's somewhere for focus to be.
    public var hasSelectableRows: Bool {
        rows.contains { $0.select != nil }
    }

    /// Settings' menus, each a place in it.
    public enum ID: Hashable, Sendable {
        case root
        case appearance, hero, heroCollection, heroPlaylist, topShelf
        case video, dolbyVisionFEL
        case audio, objectAudio, losslessAudio, audioDelay
        case playback, minimumQuality, maximumQuality, audioLanguage, subtitleLanguage, skipForward, skipBack
        case segment(MediaSegmentKind), credits
        /// The open profile, and its servers.
        case accounts
        /// The open profile's servers as a menu of their own, with Add Server at its bottom: the TV's, whose
        /// Profile & Accounts opens it from a row in place of their section.
        case servers
        /// One of the open profile's servers: its settings, and its services.
        case server(MediaServer.ID)
        case picture(ProfileID)
        /// An account's Seerr, among its server's services (the owner's ask: "a row inside for services
        /// which holds this server's seer information").
        case seerr(ProfileID)
        /// An account's Seerr's address and port as a page of their own, which iPhone, iPad and Mac open
        /// from Seerr's Address row to change them; the TV types the address in an alert.
        case seerrAddress(ProfileID)
        case developer
        case about
    }

    public struct Section: Identifiable {
        public let id: String
        public let header: String?
        /// A button at the trailing end of its header, such as Servers' Add Server, drawn borderless.
        public let accessory: Row?
        public let rows: [Row]

        init(id: String, header: String? = nil, accessory: Row? = nil, rows: [Row]) {
            self.id = id
            self.header = header
            self.accessory = accessory
            self.rows = rows
        }
    }

    /// A row of a menu: its title, the value it has now, and what selecting it does.
    public struct Row: Identifiable {
        public let id: String
        public let title: String
        /// What it's set to, at its trailing end, such as "On" or "7.1.4".
        public let value: String?
        /// What it does, shown beside the menu while it has focus.
        public let description: String?
        /// What's drawn beside the menu while it has focus, in place of the menu's own, such as a
        /// picture someone could choose.
        public let tile: Tile?
        public let kind: Kind
        /// The menu it opens, for a row that opens one.
        public let opens: SettingsMenu.ID?
        /// Whether it's on, for a setting that's on or off.
        public let isOn: Bool?
        /// What selecting it does. Nil for a row that only shows something.
        public let select: (() -> Void)?

        init(
            id: String,
            title: String,
            value: String? = nil,
            description: String? = nil,
            tile: Tile? = nil,
            kind: Kind = .action,
            opens: SettingsMenu.ID? = nil,
            isOn: Bool? = nil,
            select: (() -> Void)? = nil
        ) {
            self.id = id
            self.title = title
            self.value = value
            self.description = description
            self.tile = tile
            self.kind = kind
            self.opens = opens
            self.isOn = isOn
            self.select = select
        }

        /// How a row looks, and what selecting it is like.
        public enum Kind {
            /// Opens a menu of its own: drawn with a chevron.
            case submenu
            /// Changes its value in place, such as turning something on or off.
            case setting
            /// One of a menu's choices, checked if it's the one chosen. Choosing goes back.
            case choice(isChosen: Bool)
            /// Does something, such as testing a server's speed.
            case action
            /// Does something that can't be undone, such as removing a server: drawn in red.
            case destructive
            /// Shows a value, and can't be selected.
            case info
            /// Edits its value as text, such as a server's address: drawn with a chevron.
            case text
            /// Someone drawn large atop a menu: their picture, with an edit badge while selecting it opens
            /// the pictures to choose. Their name is the row's title. The rest of its section is drawn in
            /// place under it: their name typed in place (`name`), and buttons, borderless.
            case profile(pictureURL: URL?, initials: String)
            /// Someone's name under their picture, typed in place: borderless, with an edit symbol, its
            /// whole text selected as it's focused, so typing replaces it. Saving calls `save` with what was
            /// typed, trimmed. The row's value is their name as it is.
            case name(save: (String) -> Void)
        }
    }
}

extension SettingsMenu.Credit {
    /// The Movie Database, whose images and logos the cards of movies beyond the server show, credited in
    /// About as its API's terms ask: its logo, less prominent than Portfolio's own, and its notice. Shown
    /// whether or not the app has a key, since Seerr's posters come from TMDb's image server anyway.
    static let tmdb = SettingsMenu.Credit(
        logo: "TMDbLogo",
        name: "TMDB",
        notice: "This application uses TMDB and the TMDB APIs but is not endorsed, certified, or otherwise approved by TMDB."
    )
}
