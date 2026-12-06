import Foundation
import Observation
import PortfolioSharedSeerrClient

/// What Request opens on a movie's full-screen card or page for someone with anything to choose
/// (`MovieRequestOffer`): a panel drawn as the player's menus are (`PlayerMenu`), as Seerr's own request
/// window offers it. The version, Standard or 4K, for someone who may ask for 4K; then, under Advanced,
/// for someone Seerr takes them from, the server (only while there's more than one for the version),
/// quality profile and root folder, each a submenu showing what's chosen under it. Everything starts on
/// Seerr's default: the version's default server, and its default profile and folder.
///
/// Request isn't one of its rows but a button at its bottom (`requestButton`), which asks with what's
/// chosen, focus starting on it (the owner's call). It stays there while a submenu opens above it, so
/// what's chosen there can be asked for at once.
///
/// Choosing a version changes it in place; choosing in a submenu goes back to the panel, on the row it
/// opened from. Menu goes back out of a submenu, else closes the panel without asking.
///
/// What's sent (`options`) is the version, and for someone who may choose, the server, and its profile
/// and folder only where they aren't its defaults: left to Seerr, its override rules still apply to them,
/// as they do to Seerr's own window, which starts on what they pick.
@MainActor
@Observable
public final class MovieRequestOptionsViewModel: Identifiable {
    public let offer: MovieRequestOffer
    /// Whether the 4K version is chosen.
    public private(set) var is4K = false
    /// The server, profile and folder chosen, for the version: nil where there's none to choose.
    public private(set) var serverID: Int?
    public private(set) var profileID: Int?
    public private(set) var rootFolder: String?
    /// Where focus goes as the panel, or a submenu, opens or comes back: Request, at the panel's bottom,
    /// at first.
    public private(set) var focusTarget: PlayerMenu.Item.ID? = Row.request

    /// The submenu open, if one is.
    private var submenu: PlayerMenu.ID?
    @ObservationIgnored private let onRequest: (MovieRequestOptions) -> Void
    @ObservationIgnored private let onClose: () -> Void

    /// - Parameters:
    ///   - onRequest: asks for the movie with what's chosen, and closes the panel.
    ///   - onClose: closes the panel without asking.
    init(offer: MovieRequestOffer, onRequest: @escaping (MovieRequestOptions) -> Void, onClose: @escaping () -> Void) {
        self.offer = offer
        self.onRequest = onRequest
        self.onClose = onClose
        chooseVersion(is4K: false)
    }

    /// What Request sends: the version, and for someone who may choose them, the server, and its profile
    /// and folder where they aren't its defaults.
    public var options: MovieRequestOptions {
        guard offer.permissions.canChooseRequestOptions, let server else { return MovieRequestOptions(is4K: is4K) }
        return MovieRequestOptions(
            is4K: is4K,
            serverID: server.id,
            profileID: profileID == server.defaultProfileID ? nil : profileID,
            rootFolder: rootFolder == server.defaultRootFolder ? nil : rootFolder
        )
    }

    // MARK: Menus

    /// The panel's rows, as they are now: the version, and Advanced.
    public var menu: PlayerMenu {
        var sections: [PlayerMenu.Section] = []
        if offer.offers4K {
            sections.append(PlayerMenu.Section(id: "version", header: String(localized: "Version"), items: [
                PlayerMenu.Item(id: Row.standard, title: String(localized: "Standard"), kind: .choice(isChosen: !is4K)) { [weak self] in
                    self?.chooseVersion(is4K: false)
                },
                PlayerMenu.Item(id: Row.fourK, title: String(localized: "4K"), kind: .choice(isChosen: is4K)) { [weak self] in
                    self?.chooseVersion(is4K: true)
                },
            ]))
        }
        if offer.offersAdvanced(is4K: is4K), let server {
            var items: [PlayerMenu.Item] = []
            let servers = offer.servers(is4K: is4K)
            if servers.count > 1 {
                items.append(PlayerMenu.Item(id: Row.server, title: String(localized: "Server"), detail: server.name, kind: .submenu(serverMenu(servers))))
            }
            if !server.profiles.isEmpty {
                let detail = server.profiles.first { $0.id == profileID }?.name ?? String(localized: "Default")
                items.append(PlayerMenu.Item(id: Row.profile, title: String(localized: "Quality Profile"), detail: detail, kind: .submenu(profileMenu(server))))
            }
            if !server.rootFolders.isEmpty {
                items.append(PlayerMenu.Item(id: Row.folder, title: String(localized: "Root Folder"), detail: rootFolder ?? String(localized: "Default"), kind: .submenu(folderMenu(server))))
            }
            sections.append(PlayerMenu.Section(id: "advanced", header: String(localized: "Advanced"), items: items))
        }
        return PlayerMenu(id: Self.menuID, title: String(localized: "Request"), sections: sections)
    }

    /// The panel, or the submenu open in its place.
    public var openMenu: PlayerMenu {
        let menu = menu
        guard let submenu else { return menu }
        return menu.sections.flatMap(\.items).compactMap(\.submenu).first { $0.id == submenu } ?? menu
    }

    /// How deep what's open is: 1 for the panel, 2 for a submenu opened from it.
    public var depth: Int {
        submenu == nil ? 1 : 2
    }

    /// Request, at the panel's bottom under whichever of its menus is open, which asks with what's
    /// chosen and closes the panel.
    public var requestButton: PlayerMenu.Item {
        PlayerMenu.Item(id: Row.request, title: requestTitle, kind: .button) { [weak self] in self?.request() }
    }

    /// Select on a row or Request: a version is chosen in place, a submenu opens in the panel's place, on
    /// what's chosen in it, a choice in a submenu is made and goes back to the panel, on the row it opened
    /// from, and Request asks, from wherever it's pressed.
    public func choose(_ item: PlayerMenu.Item) {
        switch item.kind {
        case .submenu(let opened):
            submenu = opened.id
            focusTarget = opened.firstFocus(asSubmenu: true)
        case .toggle:
            item.action()
        case .choice:
            item.action()
            if let closing = submenu {
                submenu = nil
                focusTarget = row(opening: closing)
            }
        case .button:
            // The panel closes as it asks, with whatever's open in it: going back first would push the
            // panel in as it shrank.
            item.action()
        }
    }

    /// Menu: back to the panel from a submenu, on the row it opened from, else closes it without asking.
    public func back() {
        if let closing = submenu {
            submenu = nil
            focusTarget = row(opening: closing)
        } else {
            onClose()
        }
    }

    /// "Request", or "Request in 4K" with the 4K version chosen.
    private var requestTitle: String {
        is4K ? String(localized: "Request in 4K") : String(localized: "Request")
    }

    private func request() {
        onRequest(options)
    }

    /// The version's default server, at its default profile and folder.
    private func chooseVersion(is4K: Bool) {
        self.is4K = is4K
        chooseServer(offer.defaultServer(is4K: is4K))
    }

    private func chooseServer(_ server: RadarrServer?) {
        serverID = server?.id
        profileID = server.flatMap { server in server.profiles.first { $0.id == server.defaultProfileID }?.id }
        rootFolder = server.flatMap { server in server.rootFolders.first { $0.path == server.defaultRootFolder }?.path }
    }

    private var server: RadarrServer? {
        offer.servers(is4K: is4K).first { $0.id == serverID }
    }

    private func serverMenu(_ servers: [RadarrServer]) -> PlayerMenu {
        PlayerMenu(id: Self.serverMenuID, title: String(localized: "Server"), sections: [
            PlayerMenu.Section(id: "servers", header: String(localized: "Server"), items: servers.map { server in
                PlayerMenu.Item(id: "server.\(server.id)", title: Self.title(server.name, isDefault: server.isDefault), kind: .choice(isChosen: server.id == serverID)) { [weak self] in
                    self?.chooseServer(server)
                }
            }),
        ])
    }

    private func profileMenu(_ server: RadarrServer) -> PlayerMenu {
        PlayerMenu(id: Self.profileMenuID, title: String(localized: "Quality Profile"), sections: [
            PlayerMenu.Section(id: "profiles", header: String(localized: "Quality Profile"), items: server.profiles.map { profile in
                let title = Self.title(profile.name, isDefault: profile.id == server.defaultProfileID)
                return PlayerMenu.Item(id: "profile.\(profile.id)", title: title, kind: .choice(isChosen: profile.id == profileID)) { [weak self] in
                    self?.profileID = profile.id
                }
            }),
        ])
    }

    private func folderMenu(_ server: RadarrServer) -> PlayerMenu {
        PlayerMenu(id: Self.folderMenuID, title: String(localized: "Root Folder"), sections: [
            PlayerMenu.Section(id: "folders", header: String(localized: "Root Folder"), items: server.rootFolders.map { folder in
                let title = Self.title(folder.path, isDefault: folder.path == server.defaultRootFolder)
                let free = folder.freeSpace.map { String(localized: "\($0.formatted(.byteCount(style: .file))) free") }
                return PlayerMenu.Item(id: "folder.\(folder.path)", title: title, detail: free, kind: .choice(isChosen: folder.path == rootFolder)) { [weak self] in
                    self?.rootFolder = folder.path
                }
            }),
        ])
    }

    /// The row a submenu opens from.
    private func row(opening submenu: PlayerMenu.ID) -> PlayerMenu.Item.ID? {
        menu.sections.flatMap(\.items).first { $0.submenu?.id == submenu }?.id
    }

    /// "HD-1080p (Default)" for Seerr's default, as Seerr's own window marks it.
    private static func title(_ name: String, isDefault: Bool) -> String {
        isDefault ? String(localized: "\(name) (Default)") : name
    }

    /// The panel's rows, and Request below them, that UI and tests name.
    public enum Row {
        public static let request = "request"
        public static let standard = "standard"
        public static let fourK = "4k"
        public static let server = "server"
        public static let profile = "profile"
        public static let folder = "folder"
    }

    static let menuID = "requestOptions"
    static let serverMenuID = "requestOptions.server"
    static let profileMenuID = "requestOptions.profile"
    static let folderMenuID = "requestOptions.folder"
}
