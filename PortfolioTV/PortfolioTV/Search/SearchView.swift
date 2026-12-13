import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Search: the system's keyboard, with dictation and suggestions of what was found, then what the
/// profile's server has that matches what's typed (`SearchViewModel`), updating as it's typed. Once
/// something's typed, a row of filters, styled as a library's sidebar items, leads the results: Top
/// Results, each kind, then the server's genres, and last, while Seerr finds any, the titles beyond the
/// server. Top Results is a grid of movies, shows, music videos
/// and collections, with the episodes and people found in rows below; a kind's or a genre's filter is
/// a grid of its own. Selecting a poster grows it straight into the item's full-screen card, as a
/// library's does, and Back shrinks it back onto the poster. Selecting someone opens their page over
/// Search, and Back from there lands on them again.
///
/// While Seerr is available to the profile, the titles beyond the server it finds follow the grid in a
/// row of their own, in Top Results and a genre's filter, and have a filter of their own, last in the row,
/// whose grid they are. While Seerr is on its way, placeholders hold that row's place, or that grid's, so what it finds
/// moves nothing as it comes. Selecting one grows it to full screen as any, with Request and Information
/// in place of a card's actions.
///
/// With the one-line keyboard, the keyboard scrolls away as focus goes down into the results. With the
/// grid keyboard, the system puts the results beside it, where they stay within their bounds, so they
/// never slide under the keyboard or up past the divider below the suggestions. Apple keeps hiding the
/// grid keyboard for its own apps.
struct SearchView: View {
    @Bindable var viewModel: SearchViewModel
    /// Whether Search is the section on screen. Sections stay alive while another one shows.
    let isShowing: Bool
    /// Plays an item, from the beginning or resuming.
    let onPlay: PlayAction

    @Environment(\.displayScale) private var displayScale
    @Environment(\.detailPages) private var detailPages
    @FocusState private var focus: SearchFocus?
    @State private var expansion = MediaCardExpansionViewModel()
    /// Whether the system put the results beside the grid keyboard, rather than under the one-line one.
    @State private var isBesideKeyboard = false
    /// Behind everything, the keyboard too: the art of the poster focus rests on, frosted.
    @State private var backdrop = BrowsingBackdropViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                if viewModel.showsFilters {
                    filters
                }
                if let message {
                    Text(message)
                        .foregroundStyle(.secondary)
                }
                if viewModel.resultsFilter == .people {
                    peopleGrid
                } else if !viewModel.items.isEmpty {
                    itemGrid
                } else if viewModel.holdsGridForRequestService {
                    placeholderGrid
                }
                // Right under the grid, its place held while Seerr is on its way, so they move nothing as
                // they come.
                if !viewModel.titlesBeyondServer.isEmpty {
                    row(viewModel.title(of: .beyondServer)) {
                        ForEach(viewModel.titlesBeyondServer) { poster(viewModel.card(for: $0)) }
                    }
                } else if viewModel.holdsRowForTitlesBeyondServer {
                    placeholderRow(viewModel.title(of: .beyondServer))
                }
                if !viewModel.episodes.isEmpty {
                    row(viewModel.title(of: .episodes)) {
                        ForEach(viewModel.episodes) { poster(viewModel.card(for: $0)) }
                    }
                }
                if viewModel.resultsFilter == .topResults, !viewModel.people.isEmpty {
                    row(viewModel.title(of: .people)) {
                        ForEach(viewModel.people, content: person)
                    }
                }
            }
            .padding(.bottom, Metrics.bottomPadding)
        }
        // Beside the grid keyboard, within the results' own bounds, with room for a focused poster's lift.
        .scrollClipDisabled(!isBesideKeyboard)
        .contentMargins([.top, .leading], isBesideKeyboard ? Metrics.liftRoom : 0, for: .scrollContent)
        .padding([.top, .leading], isBesideKeyboard ? -Metrics.liftRoom : 0)
        .onGeometryChange(for: Bool.self) { $0.frame(in: .global).minX > Metrics.besideKeyboardMinX } action: { isBesideKeyboard = $0 }
        .searchable(text: $viewModel.text, prompt: Text("Movies, Shows, People and More"))
        .searchSuggestions {
            ForEach(viewModel.suggestions, id: \.self) { name in
                Text(name).searchCompletion(name)
            }
        }
        .disabled(expansion.blocksFocus)
        .overlay { expandedCard }
        .background { BrowsingBackdropView(viewModel: backdrop) }
        // The full-screen card's artwork fills the screen, so it's fetched at the screen's size.
        .onGeometryChange(for: CGSize.self, of: \.screenSize) { screen in
            viewModel.setArtworkSizes(
                poster: Metrics.posterSize,
                still: Metrics.stillSize,
                screen: screen,
                logo: MediaCardView.Metrics.detailsLogoSize,
                scale: displayScale
            )
        }
        .onChange(of: focus) { old, focus in
            switch focus {
            case .filter(let filter):
                // Coming into the row lands on the filter chosen: from the keyboard, tvOS put focus on the
                // nearest filter, despite the row's default, which then took over the results.
                if case .filter = old {
                    viewModel.filterFocused(filter)
                } else if filter != viewModel.chosenFilter {
                    self.focus = .filter(viewModel.chosenFilter)
                }
            case .poster(let id):
                guard let item = viewModel.foundItem(withID: id) else { break }
                viewModel.posterFocused(item)
                // Once focus rests there, the backdrop follows, with the art the poster has loaded to
                // grow into.
                backdrop.focusMoved(toArtworkAt: viewModel.card(for: item).landscapeArtworkURL)
            case .person, .detail, nil:
                break
            }
        }
        .onExitCommand(perform: exitAction)
        .onAppear { viewModel.loadGenres() }
        // As another section is chosen, a card grown out of the results goes back onto its poster at
        // once, so coming back shows the results.
        .onChange(of: isShowing) { _, isShowing in
            if isShowing {
                // What shows is searched again as Search shows again, quietly.
                viewModel.refresh()
            } else {
                expansion.collapseAtOnce()
            }
        }
        // Someone's page is built ahead once focus rests on them, so selecting them only reveals it.
        .task(id: personFocus) {
            guard let person = personFocus.flatMap(foundPerson(withID:)) else { return }
            try? await Task.sleep(for: MediaDetailPageView.Metrics.personPageBuildDelay)
            guard !Task.isCancelled else { return }
            detailPages.prepare(person)
        }
        .onChange(of: personFocus) { left, _ in
            if let person = left.flatMap(foundPerson(withID:)) { detailPages.discard(person) }
        }
    }

    /// The person found who has focus.
    private var personFocus: Person.ID? {
        if case .person(let person) = focus { person } else { nil }
    }

    private func foundPerson(withID id: Person.ID) -> Person? {
        viewModel.people.first { $0.id == id }
    }

    /// What Search says in place of results: what it finds, before anything's typed, or why it found
    /// nothing.
    private var message: String? {
        if let message = viewModel.message { return message }
        return viewModel.showsFilters ? nil : String(localized: "Search for movies, shows, episodes and people.")
    }

    // MARK: Filters

    /// Top Results, each kind, then the genres, then the titles beyond the server, each group after the
    /// first past a divider, as a library's sidebar items lie, in a row: only those with anything in them,
    /// and the one chosen. Results follow focus once it rests on one; coming into
    /// the row lands on the one chosen.
    private var filters: some View {
        let filters = viewModel.filters
        let firstGenre = filters.first { if case .genre = $0 { true } else { false } }
        return ScrollView(.horizontal) {
            HStack(spacing: Metrics.filterSpacing) {
                ForEach(filters, id: \.self) { filter in
                    if filter == firstGenre || filter == .beyondServer {
                        Divider()
                            .frame(height: Metrics.filterDividerHeight)
                            .padding(.horizontal, Metrics.filterSpacing)
                    }
                    Button {
                        viewModel.filterSelected(filter)
                    } label: {
                        Text(viewModel.title(of: filter))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .buttonStyle(LibrarySidebarView.SidebarItemButtonStyle(isShowing: filter == viewModel.chosenFilter))
                    .focused($focus, equals: .filter(filter))
                    // Marked as chosen rather than renamed, so it keeps its name for VoiceOver and tests.
                    .accessibilityAddTraits(filter == viewModel.chosenFilter ? .isSelected : [])
                    .accessibilityIdentifier("search.filter")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .focusSection()
        .defaultFocus($focus, .filter(viewModel.chosenFilter), priority: .userInitiated)
    }

    // MARK: Results

    /// The items found, as a grid that fills the width: posters, or stills for episodes and music videos
    /// on their own; in their own filter, the titles beyond the server.
    private var itemGrid: some View {
        let size = viewModel.gridShape == .still ? Metrics.stillSize : Metrics.posterSize
        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: size.width, maximum: size.width), spacing: Metrics.itemSpacing, alignment: .top)],
            alignment: .leading,
            spacing: Metrics.gridRowSpacing
        ) {
            ForEach(viewModel.items) { poster(viewModel.card(for: $0)) }
        }
        .focusSection()
    }

    /// Where what Seerr finds will be in a grid with nothing in it yet, while it's on its way: posters
    /// waiting for it, which take no focus.
    private var placeholderGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Metrics.posterSize.width, maximum: Metrics.posterSize.width), spacing: Metrics.itemSpacing, alignment: .top)],
            alignment: .leading,
            spacing: Metrics.gridRowSpacing
        ) {
            ForEach(0..<Metrics.placeholderGridCount, id: \.self) { _ in placeholderPoster }
        }
        .accessibilityHidden(true)
    }

    /// The people found, in People's filter.
    private var peopleGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Metrics.pictureSize.width, maximum: Metrics.pictureSize.width), spacing: Metrics.itemSpacing, alignment: .top)],
            alignment: .leading,
            spacing: Metrics.gridRowSpacing
        ) {
            ForEach(viewModel.people, content: person)
        }
        .focusSection()
    }

    /// A titled row that scrolls sideways, below Top Results' grid.
    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        rowLayout(title, content: content)
            .focusSection()
    }

    /// A titled row of posters waiting for what Seerr finds, holding the place of the row of them, which
    /// is as tall. It takes no focus, so it's no focus section: one with nothing in it to focus can catch
    /// moves meant for the rows beside it.
    private func placeholderRow(_ title: String) -> some View {
        rowLayout(title) {
            ForEach(0..<Metrics.placeholderRowCount, id: \.self) { _ in
                placeholderPoster
                    .accessibilityHidden(true)
            }
        }
    }

    /// A row's title over what's in it, which scrolls sideways. Lazy, as what's in each row is all one
    /// size, so only what's on screen is built and asks for its artwork: Seerr's row can run to dozens.
    private func rowLayout<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            Text(title)
                .font(Metrics.rowTitleFont)
                .vibrantTitle()
                // Apart from a filter's title, which can read the same.
                .accessibilityIdentifier("search.rowTitle")
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Metrics.itemSpacing) {
                    content()
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }

    /// A poster's place, waiting for what Seerr finds, as a card waits for its artwork.
    private var placeholderPoster: some View {
        ImagePlaceholderView()
            .environment(\.isLoadingImage, true)
            .frame(width: Metrics.posterSize.width, height: Metrics.posterSize.height)
            .clipShape(.rect(cornerRadius: MediaCardView.Metrics.posterCornerRadius))
    }

    /// A poster, which grows to full screen when selected, as a library's. An episode's still shows its
    /// show's logo, so what it is goes under it.
    private func poster(_ card: MediaCardViewModel) -> some View {
        let size = viewModel.shape(of: card.item) == .still ? Metrics.stillSize : Metrics.posterSize
        return VStack(alignment: .leading, spacing: Metrics.captionSpacing) {
            Button {
                expansion.select(card)
            } label: {
                MediaCardView(viewModel: card)
                    .frame(width: size.width, height: size.height)
                    // Settings' Developer › Search Ranking: how Search ranked a title beyond the server.
                    .overlay(alignment: .bottom) {
                        if viewModel.showsRanking, !card.item.isOnServer {
                            Text(viewModel.rankingDetails(of: card.item))
                                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.black.opacity(0.75))
                                .accessibilityHidden(true)
                        }
                    }
                    .posterLift(size: size)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        expansion.posterMoved(card.item.id, to: frame)
                    }
            }
            .buttonStyle(MediaCardButtonStyle())
            // Hidden under its card while that's open, as faint as still takes focus, for its card to
            // hand focus back to.
            .opacity(expansion.item == card.item.id ? MediaCardExpansionViewModel.hiddenPosterOpacity : 1)
            .focused($focus, equals: .poster(card.item.id))
            .environment(\.viewState, .root)
            .accessibilityIdentifier("search.poster")
            .accessibilityLabel(card.item.name)
            // "Request Movie", "Request Show", "Requested" and the like, for a title beyond the server, as its
            // poster says.
            .accessibilityValue(card.requestLabel ?? "")
            if let caption = viewModel.caption(of: card.item) {
                VStack(alignment: .leading, spacing: Metrics.captionLineSpacing) {
                    Text(card.item.name)
                        .font(.caption)
                    Text(caption)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(width: size.width, alignment: .leading)
                .accessibilityHidden(true)
            }
        }
    }

    /// Someone found, as in an item's Cast & Crew. Selecting them opens their page over Search, and Back
    /// from there lands on them again.
    private func person(_ person: Person) -> some View {
        MediaDetailPersonView(
            name: person.name,
            role: nil,
            pictureURL: viewModel.pictureURL(
                of: person,
                pixelSize: CGSize(width: Metrics.pictureSize.width * displayScale, height: Metrics.pictureSize.height * displayScale)
            )
        ) {
            detailPages.open(person) { [focus = $focus] in
                focus.wrappedValue = .person(person.id)
            }
        }
        .focused($focus, equals: .person(person.id))
    }

    /// A poster's card grown to full screen over everything, the keyboard too, with its actions.
    private var expandedCard: some View {
        GeometryReader { proxy in
            if let card = expansion.card {
                MediaCardExpansionView(
                    viewModel: expansion,
                    card: card,
                    globalFrame: proxy.frame(in: .global),
                    focus: $focus,
                    actionsFocus: .detail(card.item.id),
                    onPlay: { onPlay($0, $1, nil) }
                )
                // It appears exactly on top of its poster, so it must not fade in.
                .transition(.identity)
                .onAppear {
                    expansion.grow { [focus = $focus] in
                        // Once the actions are on screen.
                        Task { @MainActor in focus.wrappedValue = .detail(card.item.id) }
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    /// What Back does: shrinks a grown card back onto its poster. Otherwise it does what it always does.
    private var exitAction: (() -> Void)? {
        guard let item = expansion.item else { return nil }
        return { [focus = $focus] in
            expansion.collapse { focus.wrappedValue = .poster(item) }
        }
    }
}

extension SearchView {
    struct Metrics {
        static let sectionSpacing: CGFloat = 50
        static let titleSpacing: CGFloat = 24
        static let itemSpacing: CGFloat = 40
        static let gridRowSpacing: CGFloat = 48
        static let filterSpacing: CGFloat = 8
        static let filterDividerHeight: CGFloat = 40
        static let bottomPadding: CGFloat = 60
        static var rowTitleFont: Font { .headline }
        /// As the item page's Related row's.
        static let posterSize = MediaDetailPageView.Metrics.posterSize
        /// As a library's grid draws a 16:9 still.
        static let stillSize = LibraryGridView.Metrics.posterSize(for: 16 / 9)
        static let pictureSize = MediaDetailPageView.Metrics.pictureSize
        /// How many posters wait for what Seerr finds in their row, enough to reach past the screen's
        /// edge, and in their own filter's grid, enough for a few rows of it.
        static let placeholderRowCount = 8
        static let placeholderGridCount = 18
        /// Room enough for a focused still to lift clear of its caption: it grows about 17 points below
        /// its frame (`posterLift`).
        static let captionSpacing: CGFloat = 22
        static let captionLineSpacing: CGFloat = 2
        /// How far past the results' bounds a focused poster's lift may draw beside the grid keyboard:
        /// short of the keyboard and the divider below the suggestions.
        static let liftRoom: CGFloat = 20
        /// Where the results start at the least beside the grid keyboard: under the one-line keyboard,
        /// they start at the screen's safe area, 80 points in.
        static let besideKeyboardMinX: CGFloat = 300
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        SearchView(viewModel: CurrentProfileViewModel.preview().makeSearchViewModel(), isShowing: true) { _, _, _ in }
    }
}
#endif
