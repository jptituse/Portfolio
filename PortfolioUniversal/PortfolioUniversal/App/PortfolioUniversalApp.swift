//
//  PortfolioUniversalApp.swift
//  PortfolioUniversal
//

import PortfolioShared
import PortfolioSharedAetherPlaybackEngine
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedUI
import SwiftUI

/// Portfolio on iPhone, iPad and Mac. The composition root, as `PortfolioTVApp` is the TV's: the one
/// client, session manager, Seerr sign-ins and device preferences, handed to the shared `RootView` with
/// how to draw profiles and the main UI here, and AetherEngine for playback and previews.
@main
struct PortfolioUniversalApp: App {
    private let client: JellyfinServerClient
    @State private var sessionManager: SessionManager
    @State private var seerr: SeerrAccounts
    @State private var preferences: DevicePreferences
    @State private var app = AppViewModel()

    init() {
        let client = JellyfinServerClient(identity: .current())
        self.client = client
        let keychain = KeychainStorage(service: Self.keychainService)
        _sessionManager = State(initialValue: SessionManager(store: MediaServerStore(storage: keychain), authority: client))
        _seerr = State(initialValue: SeerrAccounts(storage: keychain, tmdbKey: Self.tmdbKey))
        _preferences = State(initialValue: DevicePreferences(defaults: Self.defaults))
    }

    /// The owner's TMDb key, from the app's own Secrets.plist, which git leaves out (see CLAUDE.md).
    private static var tmdbKey: TMDbKey? {
        Bundle.main.url(forResource: "Secrets", withExtension: "plist").flatMap(TMDbKey.init(secretsAt:))
    }

    private static var defaults: UserDefaults {
        #if DEBUG
        // UI tests pass a fresh suite so every launch starts with Settings as they come.
        if let suite = ProcessInfo.processInfo.environment["PORTFOLIO_DEFAULTS_SUITE"], let defaults = UserDefaults(suiteName: suite) {
            return defaults
        }
        #endif
        return .standard
    }

    private static var keychainService: String {
        #if DEBUG
        // UI tests pass a fresh service name so every launch starts signed out.
        if let override = ProcessInfo.processInfo.environment["PORTFOLIO_KEYCHAIN_SERVICE"] {
            return override
        }
        #endif
        return Bundle.main.bundleIdentifier ?? "Portfolio"
    }

    var body: some Scene {
        #if os(macOS)
        // One window, as the Mac's TV app has: a second would open a second set of profiles over the
        // same session.
        Window("Portfolio", id: AppViewModel.mainWindowID) {
            root
        }
        .defaultSize(width: Metrics.defaultWindowSize.width, height: Metrics.defaultWindowSize.height)
        .commands { PortfolioCommands() }

        // At macOS's own sizes, as System Settings is: the app's larger text and controls read far too
        // large in a list of settings (the owner saw it).
        Settings {
            SettingsWindowView(app: app)
        }
        #else
        WindowGroup {
            root
        }
        .commands { PortfolioCommands() }
        #endif
    }

    private var root: some View {
        RootView(sessionManager: sessionManager, client: client, seerr: seerr, preferences: preferences) { profiles in
            ProfilesView(viewModel: profiles)
        } main: { currentProfile in
            MainNavigationView(
                currentProfile: currentProfile,
                app: app,
                playbackEngine: AetherPlaybackEngine.about,
                // Trailers while browsing, in an engine of their own.
                makePreviewEngine: { try AetherPlaybackEngine.previewing() }
            ) {
                // Settings as they are as each player opens.
                try AetherPlaybackEngine(preferences: preferences.playback)
            }
        }
        .appTextAndControls()
        .preferredColorScheme(.dark)
        // What views keep for themselves, such as how an iPad's tabs are arranged, beside the settings.
        .defaultAppStorage(Self.defaults)
        #if os(macOS)
        // One least width, whether the sidebar shows or not, room for it beside any page's least, so the
        // window never grows as the sidebar opens, nor changes its least width (the owner saw both).
        .frame(minWidth: Metrics.minimumWindowWidth)
        #endif
    }
}

extension PortfolioUniversalApp {
    struct Metrics {
        static let defaultWindowSize = CGSize(width: 1440, height: 900)
        /// The window's least width on a Mac: a sidebar's room, about 300 points, beside a page's least,
        /// an item page's about 460 (measured). Mine.
        static let minimumWindowWidth: CGFloat = 800
    }
}
