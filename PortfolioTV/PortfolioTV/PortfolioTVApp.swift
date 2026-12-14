//
//  PortfolioTVApp.swift
//  PortfolioTV
//
//  Created by Waynar Bocangel on 11/7/26.
//

import PortfolioShared
import PortfolioSharedAetherPlaybackEngine
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedUI
import SwiftUI

@main
struct PortfolioTVApp: App {
    /// The app talks to Jellyfin and Seerr, keeps their sessions in the Keychain, and plays through
    /// AetherEngine. This is the one place those choices are made.
    private let client: JellyfinServerClient
    @State private var sessionManager: SessionManager
    @State private var seerr: SeerrAccounts
    @State private var preferences: DevicePreferences

    init() {
        let client = JellyfinServerClient(identity: .current())
        self.client = client
        let keychain = KeychainStorage(service: Self.keychainService)
        _sessionManager = State(initialValue: SessionManager(store: MediaServerStore(storage: keychain), authority: client))
        _seerr = State(initialValue: SeerrAccounts(storage: keychain, tmdbKey: Self.tmdbKey))
        _preferences = State(initialValue: DevicePreferences(defaults: Self.defaults))
    }

    /// The key to TMDb's API the app ships with, for the logos Seerr's answers leave out: the owner's, in
    /// `Secrets.plist` beside this file, which git leaves out (`ci_scripts/ci_post_clone.sh` writes it on
    /// Xcode Cloud). A build without it, as a fork's or a pull request's is, asks TMDb nothing.
    private static var tmdbKey: TMDbKey? {
        Bundle.main.url(forResource: "Secrets", withExtension: "plist").flatMap(TMDbKey.init(secretsAt:))
    }

    /// Where settings are kept.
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
        WindowGroup {
            RootView(sessionManager: sessionManager, client: client, seerr: seerr, preferences: preferences) { profiles in
                ProfilesView(viewModel: profiles)
            } main: { currentProfile in
                MainNavigationView(
                    currentProfile: currentProfile,
                    playbackEngine: AetherPlaybackEngine.about,
                    // Trailers while browsing, without changing the TV's mode.
                    makePreviewEngine: { try AetherPlaybackEngine.previewing() }
                ) {
                    // Settings as they are as each player opens.
                    try AetherPlaybackEngine(preferences: preferences.playback)
                }
            }
        }
    }
}
