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
    @State private var windowFrame = MainWindowFrame()
    /// How someone has arranged an iPad's tabs, kept on the device (`customizesTabs`).
    @AppStorage("tabCustomization") private var tabCustomization = TabViewCustomization()
    #if os(macOS)
    /// The sidebar, over the page (`overlaysSidebar(_:selection:)`).
    @State private var sidebar = MacSidebar()
    #endif
    let app: AppViewModel

    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif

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
            .showsInBar(MainSection.home, staysPut: true)
            if !navigation.librarySections.isEmpty {
                TabSection { libraryTabs } header: { sectionHeader("Libraries") }
                    .barShowsTabs(id: "libraries")
            }
            // A sidebar lists the tabs outside sections before any section, so Discover and Requests
            // are a section of their own, to follow the libraries as on the TV (the owner's ask).
            // "Seerr", which both come from, is mine.
            if navigation.listsDiscover || navigation.listsRequests {
                TabSection { requestServiceTabs } header: { sectionHeader("Seerr") }
                    .barShowsTabs(id: "seerr")
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        #if os(iOS)
        .tabViewCustomization(Self.customizesTabs ? $tabCustomization : nil)
        #endif
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { windowFrame.rect = $0 }
        .environment(\.mainWindowFrame, windowFrame)
        #if os(iOS)
        // The pointer anywhere in the window, which tells an iPad's fading it out from it leaving a view,
        // so what it lifted stays lifted (`PointerFade`).
        .onContinuousHover { phase in
            switch phase {
            case .active: PointerFade.shared.pointerMoved()
            case .ended: PointerFade.shared.hoverEnded()
            }
        }
        #endif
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
        .collapsesSidebarOnAppear(isSidebarAvailable: navigation.isSidebarAvailable) { [navigation] in
            navigation.windowSizeChanging()
        }
        #if os(iOS)
        .closesSidebarAsChosen(navigation.selection)
        #else
        .overlaysSidebar(sidebar, selection: navigation.selection)
        #endif
        .overlay(alignment: .topTrailing) { remoteControlMessage }
        .playerPresentation(navigation)
        #if os(iOS)
        .sheet(isPresented: $navigation.isShowingSettings) {
            SettingsView(viewModel: navigation.settings)
        }
        #endif
        .focusedSceneValue(\.mainNavigation, navigation)
        .onAppear {
            app.opened(navigation)
            openSettingsIfAsked()
        }
        .onDisappear { app.closed(navigation) }
        .task { await start() }
        .onChange(of: navigation.listsDiscover) { navigation.listingChanged() }
        .onChange(of: navigation.listsRequests) { navigation.listingChanged() }
        .onChange(of: navigation.currentProfile.remoteControl.playRequest) { _, request in
            if let request { navigation.play(asked: request) }
        }
        .onChange(of: scenePhase) { _, phase in
            navigation.currentProfile.trailers.isHeld = phase != .active || navigation.holdsTrailers
            navigation.currentProfile.trackReports.scenePhaseChanged(to: phase)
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
        .showsInBar(MainSection.search, staysPut: true)
        #endif
    }

    private var searchStack: some View {
        stack(for: .search) {
            SearchView(viewModel: navigation.search, browse: navigation.searchBrowse, openGenre: navigation.open, showResults: { [navigation] in navigation.paths[.search] = [] }, isFieldRequested: $navigation.isSearchFieldRequested)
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
            .showsInBar(section)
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
            .showsInBar(MainSection.discover)
        }
        if navigation.listsRequests, let requests = navigation.requests {
            Tab(value: MainSection.requests) {
                stack(for: .requests) { MediaRequestsView(viewModel: requests) }
            } label: {
                label(of: .requests)
            }
            .showsInBar(MainSection.requests)
        }
    }

    /// Whether the tab view is customizable, for its bar's sake: on an iPad. The sidebar groups the
    /// libraries, then Discover and Requests, under headers everywhere (the owner's asks: "I like the
    /// divisions with section headers bring them to iphone", and "iPad sidebar doesn't have section
    /// titles and dividers"), and an iPhone's tab bar, upright, lists their tabs as before, but an iPad's
    /// bar above the page showed each section as one item, its tabs a tap further away (seen in the
    /// simulator). Only a customizable tab view takes where each tab shows (`defaultVisibility`), so
    /// there, the sections are hidden from the bar and their tabs shown in it (`barShowsTabs(id:)`,
    /// `showsInBar(_:staysPut:)`). A customizable tab view's sidebar always has Edit, whatever can be
    /// changed (seen in the simulator: with nothing to change, it offered to drag what couldn't be
    /// dragged), so the libraries, Discover and Requests can be put in another order there, which the bar
    /// follows, and Home and Search stay where they are (mine). They can't be taken out: a tab that could
    /// was left out of the bar, whatever its default (seen in the simulator). The order is kept on the
    /// device (`tabCustomization`), and Reset puts it back.
    private static var customizesTabs: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    /// A section's header in the sidebar; on a Mac, smaller than the tabs' titles under it and medium
    /// (the owner's ask: "a bit smaller than the tab titles and be medium weight"; 13 points, mine), and
    /// on an iPhone, the system's.
    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        Text(title)
            #if os(macOS)
            .font(MainSectionLabel.Metrics.sectionHeaderFont)
            #endif
    }

    /// A tab's title and symbol, outlined as a Mac's are (the owner's ask: "the symbols in iOS still use the
    /// fill version … instead of the normal outlined version like macOS") while an iPhone offers its
    /// sidebar; an iPad's sidebar outlines them by itself, and its bar at the top shows titles alone. A tab
    /// bar at the bottom, with no sidebar, has the system's filled symbols (the owner's ask: "if we're on
    /// the tab bar mode (not sidebar) bring back the home fill symbol and the movies fill symbol").
    private func label(of section: MainSection) -> some View {
        #if os(iOS)
        MainSectionLabel(section: section, isOutlined: UIDevice.current.userInterfaceIdiom == .phone && navigation.isSidebarAvailable)
        #else
        MainSectionLabel(section: section)
        #endif
    }

    private func stack(for section: MainSection, @ViewBuilder root: () -> some View) -> some View {
        SectionStack(navigation: navigation, section: section) {
            root()
                // From the top, a page is the section's only one; from a page, it goes over it.
                .opensPages(of: navigation, in: section, fromTop: true)
                #if os(iOS)
                .navigationDestination(for: Page.self) { page in
                    self.page(page, in: section)
                        .pageZoom(from: navigation.zoomSource(of: page))
                }
                #endif
                .clearToolbar()
                #if os(iOS)
                .modifier(ProfileMenuOutsideSidebar(navigation: navigation))
                #endif
        } page: { page in
            self.page(page, in: section)
        }
        .profileActions(of: navigation, in: section)
        #if os(iOS)
        // A tab in a section takes no taps along the screen's edges while the sidebar is hidden, unless
        // this undoes it.
        .passesTabSectionEdgeTaps()
        .overlaysSidebar()
        #endif
        #if os(macOS)
        // The app's body again, under the sidebar's smaller titles.
        .font(.app(.body))
        .underSidebar(sidebar)
        #endif
    }

    /// A page pushed onto `section`.
    private func page(_ page: Page, in section: MainSection) -> some View {
        PageView(page: page)
            .pageTransition(navigation.arrival(of: page), isLeaving: navigation.leavingPages.contains(page)) {
                navigation.goBack(from: page, in: section)
            }
            .opensPages(of: navigation, in: section, fromTop: false)
            .clearToolbar()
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

    /// Opens Settings › Profile & Accounts, as the profile picker's Profile Settings asks: in its own
    /// window on a Mac, else over the main UI.
    private func openSettingsIfAsked() {
        guard navigation.currentProfile.takeOpensOnSettings() else { return }
        navigation.settings.open(.accounts)
        #if os(macOS)
        openSettings()
        #else
        navigation.isShowingSettings = true
        #endif
    }

    private func start() async {
        navigation.currentProfile.remoteControl.start()
        navigation.currentProfile.trackReports.start()
        navigation.requests?.start()
        await navigation.libraries.load()
    }
}

/// A section's navigation stack, whose path is its own state, kept in step with the section's pages
/// (`MainNavigationViewModel.paths`) both ways: a page opened, Back, ⌘[ and going back to a section's top
/// change the view model's, and the stack's own Back changes its own.
///
/// **Bound to the view model's pages, a Mac showed nothing pushed onto any tab's stack but the one showing
/// as the window opened** (macOS 27.2, a sidebar-adaptable tab view): pages opened from Search and the
/// libraries went onto their paths and were never built, while Home's opened, since the app opens on
/// Home (the owner's report: "clicking on cards in the search view still doesn't do anything").
/// Reproduced every time in a scratch app of a sidebar-adaptable tab view of stacks, with no search
/// field in it; a stack bound to its own state, kept in step as here, showed every page, in every tab,
/// with Portfolio's toolbar, bars and search field too, and went back as its pages were taken off.
///
/// On a Mac, the stack only holds the section's toolbar, and the section draws its pages itself, so they
/// move as they come and go (`PageStack`).
private struct SectionStack<Root: View, PageContent: View>: View {
    let navigation: MainNavigationViewModel
    let section: MainSection
    @ViewBuilder let root: Root
    let page: (Page) -> PageContent

    @State private var path: [Page] = []
    /// What its posters and the pages they open share, which a page grows out of its poster by.
    @Namespace private var zoom

    var body: some View {
        #if os(macOS)
        NavigationStack {
            PageStack(navigation: navigation, section: section, root: root, page: page)
        }
        #else
        NavigationStack(path: $path) {
            root
        }
        .environment(\.pageZoom, zoom)
        .onChange(of: navigation.paths[section, default: []], initial: true) { _, pages in
            guard path != pages else { return }
            // A page come in over the art it was opened from goes on without the slide: asked of the
            // navigation's paths in a transaction without animations, the push still slid, as this copy
            // of them takes a transaction of its own.
            if let last = pages.last, !path.contains(last), navigation.arrival(of: last) != nil {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { path = pages }
            } else if let last = path.last, !pages.contains(last), navigation.leavingPages.contains(last) {
                // And so does one that has gone back to it as it came.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { path = pages }
                navigation.left(last)
            } else {
                path = pages
            }
        }
        .onChange(of: path) { _, pages in
            if navigation.paths[section, default: []] != pages { navigation.paths[section] = pages }
        }
        #endif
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

private extension TabContent {
    /// A tab shown in a customizable tab view's bar, not only its sidebar, which someone can move unless
    /// it `staysPut` (`MainNavigationView.customizesTabs`).
    func showsInBar(_ section: MainSection, staysPut: Bool = false) -> some TabContent<TabValue> {
        customizationID(section.customizationID)
            .defaultVisibility(.visible, for: .tabBar)
            #if os(iOS)
            .customizationBehavior(staysPut ? .disabled : .reorderable, for: .sidebar, .tabBar)
            #endif
    }

    /// A section shown only in a customizable tab view's sidebar to start with, its tabs in the bar on
    /// their own (`MainNavigationView.customizesTabs`).
    func barShowsTabs(id: String) -> some TabContent<TabValue> {
        customizationID(id)
            .defaultVisibility(.hidden, for: .tabBar)
    }
}
