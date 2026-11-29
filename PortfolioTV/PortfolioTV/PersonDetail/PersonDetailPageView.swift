import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A person's page, laid out in the item page's language, over what opened it: their picture, blurred
/// under the system's material and the item page's gray wash, behind it all; at the top, their picture
/// in a circle, then their name, when and where they were born and when they died, and their biography,
/// cut short with MORE; then a row of their movies and a row of their shows on the server, newest first.
///
/// Who they are is one button, with no platter until it has focus, as an item page's facts, which opens
/// their whole biography in the item page's panel. It's there from the start, their name with it, so
/// focus lands on it as the page opens, before the server has said anything. The posters grow straight
/// to full screen, as an item page's Related row's do, and their Information opens their own page over
/// this one. Back closes the panel, shrinks a card back onto its poster, or closes the page, focus
/// landing on whoever opened it (`onClose`).
///
/// It's built ahead, hidden (`isRevealed`), while focus rests on them where they're listed, so opening it
/// only reveals it, and it fades in over what's showing, as an episode's page does.
struct PersonDetailPageView: View {
    let viewModel: PersonDetailViewModel
    /// Whether it shows, rather than built ahead, hidden.
    let isRevealed: Bool
    /// Plays an item, from the beginning or resuming.
    let onPlay: PlayAction
    /// Back from the page, which then goes.
    let onClose: () -> Void

    @Environment(\.displayScale) private var displayScale
    @FocusState private var focus: PersonDetailFocus?
    @State private var expansion = MediaCardExpansionViewModel()
    /// Whether their whole biography shows, in a panel over the page.
    @State private var showsBiography = false
    /// The poster focus was on last in each row, where focus coming back into the row lands: else its
    /// first, as from who they are above, where tvOS picked a poster under the middle of that wide
    /// button.
    @State private var postersLeftBehind: [PersonDetailViewModel.Row: MediaItem.ID] = [:]

    var body: some View {
        GeometryReader { proxy in
            let screen = proxy.screenSize
            ZStack {
                backdrop(screen: screen)
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                        header
                        ForEach(viewModel.rows, id: \.self, content: row)
                        if let message = viewModel.message {
                            Text(message)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, Metrics.margin)
                        }
                    }
                    .padding(.top, Metrics.top)
                    .padding(.bottom, Metrics.bottom)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .disabled(expansion.blocksFocus || showsBiography)

                expandedCard

                if showsBiography {
                    biographyPanel
                        .transition(MediaDetailPageView.Metrics.panelTransition)
                }
            }
            .animation(MediaDetailPageView.Metrics.panelMotion, value: showsBiography)
            .onChange(of: screen, initial: true) { _, screen in
                viewModel.setArtworkSizes(poster: Metrics.posterSize, screen: screen, logo: MediaCardView.Metrics.detailsLogoSize, scale: displayScale)
            }
        }
        .ignoresSafeArea()
        // Built ahead, hidden, it's one element without its identifier: XCUITest on tvOS still lists
        // what's hidden from accessibility.
        .accessibilityElement(children: isRevealed ? .contain : .ignore)
        .accessibilityIdentifier(isRevealed ? "person.page" : "")
        .defaultFocus($focus, .about)
        .onExitCommand(perform: back)
        .task { await viewModel.load() }
        .onChange(of: isRevealed, initial: true) { _, revealed in
            if revealed {
                // With nothing under it to hand focus over from.
                Task { focus = .about }
            } else {
                showsBiography = false
            }
        }
        .onChange(of: focus) { _, focus in
            guard case .poster(let item) = focus else { return }
            viewModel.posterFocused(item)
            if let row = viewModel.row(of: item) { postersLeftBehind[row] = item }
        }
    }

    // MARK: Who they are

    /// Their picture blurred behind the page: the very image the header draws, so it loads once. It's
    /// blurred itself as well as under the material (`backdropBlur`): a material doesn't blur while
    /// anything around it is see-through, so as the page faded in, the picture showed sharp across the
    /// screen until the fade ended, then blurred at once.
    private func backdrop(screen: CGSize) -> some View {
        ZStack {
            Color.black
            RemoteImageView(url: pictureURL, priority: .high) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .blur(radius: Metrics.backdropBlur, opaque: true)
            } placeholder: {
                Color.clear
            }
            .frame(width: screen.width, height: screen.height)
            .clipped()
            Rectangle()
                .fill(MediaDetailPageView.Metrics.material)
            MediaDetailPageView.Metrics.wash
        }
        .frame(width: screen.width, height: screen.height)
        .accessibilityHidden(true)
    }

    private var pictureURL: URL? {
        viewModel.pictureURL(pixelSize: CGSize(width: Metrics.pictureSize * displayScale, height: Metrics.pictureSize * displayScale))
    }

    /// Their picture, then who they are, as tall as that can be, so nothing below moves as it comes in.
    private var header: some View {
        HStack(alignment: .center, spacing: Metrics.pictureSpacing) {
            picture
            Button {
                if viewModel.biography != nil { showsBiography = true }
            } label: {
                about
            }
            .buttonStyle(MediaDetailPageView.FactsButtonStyle())
            // Its text, not its platter, lines up beside the picture.
            .padding(.horizontal, -MediaDetailPageView.Metrics.factsInset)
            .focused($focus, equals: .about)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("person.about")
        }
        .frame(height: Metrics.headerHeight)
        .padding(.horizontal, Metrics.margin)
        .animation(Metrics.detailsFade, value: viewModel.details)
    }

    private var picture: some View {
        RemoteImageView(url: pictureURL, priority: .high) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            ZStack {
                Color.white.opacity(Metrics.placeholderOpacity)
                Text(MediaDetailPersonView.Label.initials(of: viewModel.name))
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Metrics.pictureSize, height: Metrics.pictureSize)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    /// Their name, "Born" and "Died", their labels dimmest, as a full-screen card's credits, and their
    /// biography.
    private var about: some View {
        VStack(alignment: .leading, spacing: Metrics.aboutLineSpacing) {
            Text(viewModel.name)
                .font(Metrics.nameFont)
                .lineLimit(1)
            ForEach(viewModel.facts) { fact in
                Text("\(Text(fact.label).foregroundStyle(.white.opacity(Metrics.factLabelOpacity))) \(fact.value)")
                    .font(Metrics.factFont)
                    .foregroundStyle(.white.opacity(Metrics.factValueOpacity))
                    .lineLimit(1)
            }
            // Out to the screen's margin; without one, its platter only as wide as what's known.
            if let biography = viewModel.biography {
                BiographyText(text: biography)
                    .frame(width: Metrics.aboutWidth, alignment: .leading)
                    .padding(.top, Metrics.biographySpacing)
            }
        }
    }

    /// Their name, birth and death on a line under it, as an item's genres under its title, and their
    /// whole biography, in the item page's panel, which scrolls a biography too long to fit.
    private var biographyPanel: some View {
        MediaDetailPanelView.Frame(title: viewModel.name, subtitle: viewModel.factsLine, onClose: closeBiography) {
            if let biography = viewModel.biography {
                Text(biography)
                    .font(.callout)
            }
        }
        .accessibilityIdentifier("person.biography")
    }

    private func closeBiography() {
        showsBiography = false
        focus = .about
    }

    // MARK: What they're in

    /// A titled row that scrolls sideways, to the screen's edges, as an item page's. Not lazy, as
    /// Home's rows aren't: the posters past those drawn are space of their own size, so it lays out
    /// exactly as it would.
    private func row(_ row: PersonDetailViewModel.Row) -> some View {
        let cards = viewModel.cards(in: row)
        return VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            Text(viewModel.title(of: row))
                .font(Metrics.rowTitleFont)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Metrics.margin)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Metrics.itemSpacing) {
                    ForEach(Array(cards.enumerated()), id: \.element.item.id) { index, card in
                        if viewModel.isDrawn(index, in: row) {
                            poster(card)
                        } else {
                            Color.clear
                                .frame(width: Metrics.posterSize.width, height: Metrics.posterSize.height)
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .contentMargins(.horizontal, Metrics.margin, for: .scrollContent)
        }
        .focusSection()
        .defaultFocus($focus, (postersLeftBehind[row] ?? cards.first?.item.id).map(PersonDetailFocus.poster), priority: .userInitiated)
    }

    /// A poster, which grows to full screen when selected, as an item page's Related row's.
    private func poster(_ card: MediaCardViewModel) -> some View {
        Button {
            expansion.select(card)
        } label: {
            MediaCardView(viewModel: card)
                .frame(width: Metrics.posterSize.width, height: Metrics.posterSize.height)
                .contentShape(.hoverEffect, .rect(cornerRadius: MediaCardView.Metrics.posterCornerRadius))
                .hoverEffect(.highlight)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    expansion.posterMoved(card.item.id, to: frame)
                }
        }
        .buttonStyle(MediaCardButtonStyle())
        // Hidden under its card while that's open, as faint as still takes focus, for its card to hand
        // focus back to.
        .opacity(expansion.item == card.item.id ? MediaCardExpansionViewModel.hiddenPosterOpacity : 1)
        .focused($focus, equals: .poster(card.item.id))
        .environment(\.viewState, .root)
        .accessibilityIdentifier("person.poster")
        .accessibilityLabel(card.item.name)
    }

    /// A poster's card grown to full screen over the page, with its actions.
    private var expandedCard: some View {
        GeometryReader { proxy in
            if let card = expansion.card {
                MediaCardExpansionView(
                    viewModel: expansion,
                    card: card,
                    globalFrame: proxy.frame(in: .global),
                    focus: $focus,
                    actionsFocus: .expanded(card.item.id),
                    onPlay: { onPlay($0, $1, nil) }
                )
                // It appears exactly on top of its poster, so it must not fade in.
                .transition(.identity)
                .onAppear {
                    expansion.grow { [focus = $focus] in
                        Task { @MainActor in focus.wrappedValue = .expanded(card.item.id) }
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: Moving

    /// Back closes the biography's panel, shrinks a card back onto its poster, or closes the page.
    private func back() {
        if showsBiography {
            closeBiography()
        } else if let item = expansion.item {
            expansion.collapse { [focus = $focus] in focus.wrappedValue = .poster(item) }
        } else {
            onClose()
        }
    }
}

extension PersonDetailPageView {
    /// Their biography cut short after `Metrics.biographyLines` lines, as the player's overview is: if
    /// there's more, the last line fades out before a bold MORE at its end, and Select shows it whole.
    struct BiographyText: View {
        let text: String
        /// One line's height, and the whole biography's, as they'd lay out with no limit.
        @State private var lineHeight: CGFloat = 0
        @State private var fullHeight: CGFloat = 0

        var body: some View {
            let height = lineHeight * CGFloat(Metrics.biographyLines)
            let isTruncated = lineHeight > 0 && fullHeight > height + 1
            Text(text)
                .font(Metrics.biographyFont)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, maxHeight: lineHeight > 0 ? height : nil, alignment: .topLeading)
                .clipped()
                .mask {
                    if isTruncated {
                        VStack(spacing: 0) {
                            Rectangle()
                            HStack(spacing: 0) {
                                Rectangle()
                                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: Metrics.fadeWidth)
                                Color.clear
                                    .frame(width: Metrics.moreReserve)
                            }
                            .frame(height: lineHeight)
                        }
                    } else {
                        Rectangle()
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isTruncated {
                        Text("MORE")
                            .font(Metrics.moreFont)
                            .foregroundStyle(.white)
                    }
                }
                .background {
                    ZStack(alignment: .topLeading) {
                        Text(verbatim: "M")
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { lineHeight = $0 }
                        Text(text)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { fullHeight = $0 }
                    }
                    .font(Metrics.biographyFont)
                    .hidden()
                    .accessibilityHidden(true)
                }
        }
    }
}
