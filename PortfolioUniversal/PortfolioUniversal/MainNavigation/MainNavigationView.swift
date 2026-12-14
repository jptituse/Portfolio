import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// The open profile's main UI: a sidebar wherever there's room for one, else a tab bar
/// (`sidebarAdaptable`), with Home, Search, the libraries, Discover and Requests, opening with the
/// sidebar collapsed (`collapsesSidebarOnAppear()`). Each section is a navigation stack of the pages
/// opened from it, and Play plays over everything.
///
/// Search leads the sidebar, as it does on the TV, and Discover and Requests follow the libraries, on a
/// Mac a section of their own (the owner's asks); on iPhone and iPad, where a tab in a section can't be
/// tapped along the screen's edge, no section holds them, and Search sits at the tab bar's end. A Mac's
/// toolbar is clear but for the scroll edge effect over what scrolls under it. The profile and Settings
/// sit at the sidebar's bottom (the owner's asks), and on an iPhone, or an iPad window as narrow, where no
/// sidebar can show, in the toolbar.
struct MainNavigationView: View {
    @State private var navigation: MainNavigationViewModel
    /// Where the window's content is, which popovers open within (`mainWindowFrame`).
    @State private var windowFrame: CGRect?
    let app: AppViewModel

    @Environment(\.scenePhase) private var scenePhase

    /// - Parameters:
    ///   - playbackEngine: the engine's name and version, for Settings' About.
    ///   - makePreviewEngine: makes the engine trailers play in while browsing.
    ///   - makePlaybackEngine: makes a player's engine, with the settings as they are.
    init(
        currentProfile: CurrentProfileViewModel,
        app: AppViewModel,
        playbackEngine: (name: String, version: String),
        makePreviewEngine: TrailerPreviews.MakeEngine? = nil,
        makePlaybackEngine: @escaping () throws -> any PlaybackEngine
    ) {
        currentProfile.trailers.makeEngine = makePreviewEngine
        _navigation = State(initialValue: MainNavigationViewModel(
            currentProfile: currentProfile,
            playbackEngine: playbackEngine,
            makePlaybackEngine: makePlaybackEngine
        ))
        self.app = app
    }

    var body: some View {
        TabView(selection: $navigation.selection) {
            searchTab
            Tab(value: MainSection.home) {
                stack(for: .home) { HomeView(viewModel: navigation.home, isCovered: navigation.isPlayerUp || navigation.isShowingSettings) }
            } label: {
                label(of: .home)
            }
            #if os(macOS)
            if !navigation.librarySections.isEmpty {
                TabSection { libraryTabs } header: { sectionHeader("Libraries") }
            }
            // A Mac's sidebar lists the tabs outside sections before any section, so Discover and
            // Requests are a section of their own, to follow the libraries as on the TV (the owner's
            // ask). "Seerr", which both come from, is mine.
            if navigation.listsDiscover || navigation.listsRequests {
                TabSection { requestServiceTabs } header: { sectionHeader("Seerr") }
            }
            #else
            // No sections on iPhone and iPad, the tabs in the same order: in iOS 27.2 a tab in a
            // `TabSection` keeps every tap along the screen's top and leading edges, as deep as the safe
            // area there, from reaching its page whenever the sidebar is hidden (measured in the
            // simulator, bare SwiftUI too: on an iPhone 18 Pro Max on its side a 62-point strip down its
            // leading edge, which held the sidebar's own button, on an iPad mini the status bar's 32
            // points; a tab outside a section had none). The owner saw Requests' filters and the
            // sidebar's button take no tap on an iPhone Duo's open screen, which the simulator can't
            // show from the command line; that this was why is a guess.
            libraryTabs
            requestServiceTabs
            #endif
        }
        .tabViewStyle(.sidebarAdaptable)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { windowFrame = $0 }
        .environment(\.mainWindowFrame, windowFrame)
        .placesTabs()
        #if os(macOS)
        // A Mac's sidebar a size down from the app's text (the owner's ask: "a bit smaller"): rows of the
        // medium size, 32 points tall, whose titles take the font around the tab view, never one on a
        // tab's label, and at the large size, 40 tall, stayed at 17 points with 15 asked (measured), so the
        // sidebar's font goes here, and each tab's page has the app's body back (`stack`).
        .environment(\.sidebarRowSize, .medium)
        .font(MainSectionLabel.Metrics.rowFont)
        #endif
        .tabViewSidebarBottomBar {
            SidebarAccountBar(navigation: navigation)
        }
        .collapsesSidebarOnAppear()
        .overlay(alignment: .topTrailing) { remoteControlMessage }
        .playerPresentation(navigation)
        #if os(iOS)
        .sheet(isPresented: $navigation.isShowingSettings) {
            SettingsView(viewModel: navigation.settings)
        }
        #endif
        .focusedSceneValue(\.mainNavigation, navigation)
        .onAppear { app.opened(navigation) }
        .onDisappear { app.closed(navigation) }
        .task { await start() }
        .onChange(of: navigation.listsDiscover) { navigation.listingChanged() }
        .onChange(of: navigation.listsRequests) { navigation.listingChanged() }
        .onChange(of: navigation.currentProfile.remoteControl.playRequest) { _, request in
            if let request { navigation.play(asked: request) }
        }
        .onChange(of: scenePhase) { _, phase in
            navigation.currentProfile.trailers.isHeld = phase != .active || navigation.isPlayerUp
        }
    }

    /// Search, leading the sidebar as on the TV (the owner's ask). On iPhone and iPad it's the search
    /// tab (`role: .search`), which leads the sidebar declared first and sits at the tab bar's trailing
    /// end (seen in the simulator). On a Mac it's a tab like any other, its field in the toolbar: a Mac's
    /// sidebar puts a search tab after the other tabs outside sections, wherever it's declared, so it
    /// couldn't lead the sidebar (measured).
    @TabContentBuilder<MainSection> private var searchTab: some TabContent<MainSection> {
        #if os(macOS)
        Tab(MainSection.search.title, systemImage: MainSection.search.systemImage, value: MainSection.search) {
            searchStack
        }
        #else
        Tab(value: MainSection.search, role: .search) {
            searchStack
        }
        #endif
    }

    private var searchStack: some View {
        stack(for: .search) {
            SearchView(viewModel: navigation.search, browse: navigation.searchBrowse, openGenre: navigation.open, fieldRequests: navigation.searchFieldRequests)
        }
    }

    /// A tab for each library section.
    @TabContentBuilder<MainSection> private var libraryTabs: some TabContent<MainSection> {
        ForEach(navigation.librarySections, id: \.self) { section in
            Tab(value: section) {
                stack(for: section) { library(of: section) }
            } label: {
                label(of: section)
            }
        }
    }

    /// Discover and Requests, while they're listed.
    @TabContentBuilder<MainSection> private var requestServiceTabs: some TabContent<MainSection> {
        if navigation.listsDiscover {
            Tab(value: MainSection.discover) {
                stack(for: .discover) { LibraryView(viewModel: navigation.discover) }
            } label: {
                label(of: .discover)
            }
        }
        if navigation.listsRequests, let requests = navigation.requests {
            Tab(value: MainSection.requests) {
                stack(for: .requests) { MediaRequestsView(viewModel: requests) }
            } label: {
                label(of: .requests)
            }
        }
    }

    #if os(macOS)
    /// A section's header in a Mac's sidebar, smaller than the tabs' titles under it and medium
    /// (the owner's ask: "a bit smaller than the tab titles and be medium weight"; 13 points, mine).
    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(MainSectionLabel.Metrics.sectionHeaderFont)
    }
    #endif

    /// A tab's title and symbol, outlined while an iPhone offers its sidebar.
    private func label(of section: MainSection) -> some View {
        #if os(iOS)
        MainSectionLabel(section: section, isOutlined: navigation.isSidebarAvailable && UIDevice.current.userInterfaceIdiom == .phone)
        #else
        MainSectionLabel(section: section)
        #endif
    }

    private func stack(for section: MainSection, @ViewBuilder root: () -> some View) -> some View {
        NavigationStack(path: navigation.path(for: section)) {
            root()
                .navigationDestination(for: Page.self) { page in
                    PageView(page: page)
                        .clearToolbar()
                }
                .clearToolbar()
                #if os(iOS)
                .modifier(ProfileMenuOutsideSidebar(navigation: navigation))
                #endif
        }
        .profileActions(of: navigation, in: section)
        #if os(macOS)
        // The app's body again, under the sidebar's smaller titles.
        .font(.app(.body))
        #endif
    }

    @ViewBuilder private func library(of section: MainSection) -> some View {
        if case .library(let scope) = section {
            LibraryView(viewModel: navigation.libraries.viewModel(for: scope))
        }
    }

    private var remoteControlMessage: some View {
        RemoteControlMessageView(viewModel: navigation.currentProfile.remoteControl)
            .padding()
    }

    private func start() async {
        navigation.currentProfile.remoteControl.start()
        navigation.requests?.start()
        await navigation.libraries.load()
    }
}

#if os(iOS)
/// The profile's menu in the toolbar, only where there's no sidebar to hold it. Wherever a sidebar can
/// show, even while the tabs show as a bar beside or above the page, the sidebar has the profile at its
/// bottom (`SidebarAccountBar`), as a Mac's does (the owner's asks). From iOS 27 that's the system's
/// own word (`isTabViewSidebarAvailable`): an iPhone can offer a sidebar while it's compact, and a
/// compact iPhone Duo offered none, its tabs a bar down its side (seen in the simulator). Before, it's
/// a compact width.
private struct ProfileMenuOutsideSidebar: ViewModifier {
    let navigation: MainNavigationViewModel

    func body(content: Content) -> some View {
        if #available(iOS 27, *) {
            content.modifier(BySidebarAvailability(navigation: navigation))
        } else {
            content.modifier(BySizeClass(navigation: navigation))
        }
    }

    @available(iOS 27, *)
    private struct BySidebarAvailability: ViewModifier {
        let navigation: MainNavigationViewModel

        @Environment(\.isTabViewSidebarAvailable) private var isSidebarAvailable

        func body(content: Content) -> some View {
            content
                .modifier(ToolbarMenu(navigation: navigation, isShown: !isSidebarAvailable))
                // Up to the tabs' labels, which can't read it (`MainSectionLabel`).
                .onChange(of: isSidebarAvailable, initial: true) { navigation.isSidebarAvailable = isSidebarAvailable }
        }
    }

    private struct BySizeClass: ViewModifier {
        let navigation: MainNavigationViewModel

        @Environment(\.horizontalSizeClass) private var horizontalSizeClass

        func body(content: Content) -> some View {
            content.modifier(ToolbarMenu(navigation: navigation, isShown: horizontalSizeClass == .compact))
        }
    }

    private struct ToolbarMenu: ViewModifier {
        let navigation: MainNavigationViewModel
        let isShown: Bool

        func body(content: Content) -> some View {
            content.toolbar {
                if isShown {
                    ToolbarItem(placement: .primaryAction) {
                        CurrentProfileMenu(navigation: navigation)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
        }
    }
}
#endif

private extension View {
    /// A sidebar wherever there's room for one, and a tab bar where there isn't (the owner's ask: on
    /// an iPhone opened up on its side, "show a sidebar instead of the controls … auto switch to a
    /// bottom tab bar when small enough and a sidebar when big enough"), starting collapsed (the owner's
    /// ask): iPad's adaptable bar starts as the tab bar its sidebar collapses into, and from iOS 27 an
    /// iPhone, whose bar can't adapt, shows a sidebar wherever the system offers one
    /// (`defaultTabBarPlacement`), which `collapsesSidebarOnAppear()` hides. Seen in the simulator: an
    /// iPad opens on the bar, and an iPhone, and an iPhone Duo's screen, offered no sidebar.
    @ViewBuilder func placesTabs() -> some View {
        #if os(iOS)
        if #available(iOS 27, *) {
            defaultAdaptableTabBarPlacement(.tabBar)
                .defaultTabBarPlacement(.sidebar)
        } else {
            defaultAdaptableTabBarPlacement(.tabBar)
        }
        #else
        self
        #endif
    }

    /// On a Mac, a toolbar with no background of its own (the owner's ask): what's under it shows
    /// through, and what scrolls under it is softened by the scroll edge effect alone.
    func clearToolbar() -> some View {
        #if os(macOS)
        toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        #else
        self
        #endif
    }
}
