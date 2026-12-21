import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A related media group at rest: a titled, horizontally scrolling row of posters inside the browsing
/// view. Opening the row hands its items over to `RelatedMediaGroupCarouselView`, and the posters hide
/// underneath. Each poster reports where it is, so the cards can grow out of it and land back on it.
///
/// A collection's row (#107) has no title over it: its section is as tall as the screen, showing its
/// collection's backdrop edge to edge, which stays where it is on the screen as the page scrolls
/// (`collectionBackdrop(_:)`), and what the collection is is the row's first item,
/// filling the first third of the screen before the posters and scrolling with them, but never taking
/// focus.
///
/// It's equal to another for the same row, open or not, in the same browsing view, so the browsing view
/// drawing its rows again, as it does whenever focus moves, doesn't build every row again: given a
/// closure, which never compares equal, each row's body ran on every press, rows times posters, just as
/// tvOS started moving focus. What the row shows comes from its view model, which it follows itself.
struct RelatedMediaGroupPosterView: View, Equatable {
    let viewModel: RelatedMediaGroupViewModel
    let isOpen: Bool
    var focus: FocusState<BrowsingFocus?>.Binding
    /// The browsing view's, which a poster selected opens the row on.
    let browsing: MediaBrowsingViewModel
    /// Whether its posters lift with focus: only near the row focus is in (see
    /// `MediaBrowsingView.liftsPosters(inRow:)`). Turned off rather than taken away, so nothing in the
    /// row is built anew.
    var liftsPosters = true
    /// Whether it draws its posters: only near the row focus is in (see
    /// `MediaBrowsingView.drawsPosters(inRow:)`). Otherwise each is space of its own size, so the row
    /// lays out, and scrolls, just as it would.
    var drawsPosters = true

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.viewModel === rhs.viewModel && lhs.browsing === rhs.browsing && lhs.isOpen == rhs.isOpen
            && lhs.liftsPosters == rhs.liftsPosters && lhs.drawsPosters == rhs.drawsPosters
    }

    var body: some View {
        let isCollection = viewModel.collection != nil
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            if !isCollection {
                Text(viewModel.group.title)
                    .font(.callout)
                    .fontWeight(.semibold)
                    // See-through, taking on the colors of the banner or the backdrop behind it.
                    .vibrantTitle()
            }
            ScrollViewReader { scroller in
                ScrollView(.horizontal) {
                    // Not lazy: a lazy stack estimates where the posters it isn't drawing are from the ones
                    // it has measured. A wide poster throws that off, and the whole row jumps. Posters
                    // past those drawn are space of their own size instead, so the row lays out exactly.
                    HStack(spacing: viewModel.posterSpacing) {
                        // A collection's description, first, as wide as the room left before its first
                        // poster, a third of the way across the screen, less the space after it.
                        if let collection = viewModel.collection, viewModel.leadingRoom > viewModel.posterSpacing {
                            CollectionRowDescriptionView(
                                description: collection,
                                logoURL: viewModel.collectionLogoURL(fitting: CollectionRowDescriptionView.Metrics.logoFit.maxSize)
                            )
                            .frame(width: viewModel.leadingRoom - viewModel.posterSpacing, alignment: .leading)
                        }
                        ForEach(Array(viewModel.group.items.enumerated()), id: \.element.id) { index, item in
                            Group {
                                if drawsPosters && viewModel.isDrawn(index) {
                                    poster(for: item)
                                } else {
                                    standIn(for: item)
                                }
                            }
                            .id(item.id)
                        }
                    }
                    .padding(.trailing, viewModel.isMakingRoomToExtend ? viewModel.extensionRoom : 0)
                    .padding(.vertical, Metrics.verticalPadding)
                    // Pushed along by a poster widening past the row's trailing edge, which the row
                    // then scrolls instead (`RelatedMediaGroupViewModel.widenShift`).
                    .offset(x: -viewModel.widenShift)
                }
                .scrollClipDisabled()
                // Its posters' middle, as its padding above and below is the same: what the page scrolls
                // to the screen's middle for a special section (`BrowsingScrollSpan`).
                .overlay {
                    Color.clear
                        .frame(width: 0, height: 0)
                        .id(Metrics.postersID(viewModel.group.id))
                        .accessibilityHidden(true)
                }
                // Moving on from a wide poster, the row scrolls where tvOS would with the poster narrow.
                .scrollTargetBehavior(ScrollBehavior(viewModel: viewModel))
                .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, geometry in
                    viewModel.rowScrolled(geometry)
                }
                // Keeps the wide poster in view. As it widens at rest, the posters are pushed along in the
                // animation that widens it, then the row scrolls as far instead
                // (`RelatedMediaGroupViewModel.widenShift`). While the row is open it's hidden, and it
                // must already be in place when the cards close back onto it, so that doesn't animate.
                // It does wait for the row to be laid out at its new width, or the last poster has
                // nowhere to go.
                .onAppear { viewModel.scrollToPosterEnd = { scroller.scrollTo($0, anchor: .trailing) } }
                .onChange(of: viewModel.extendedItem) { _, item in
                    guard let item, isOpen else { return }
                    Task { @MainActor in scroller.scrollTo(item) }
                }
            }
        }
        // A collection's section is as tall as the screen, its posters in its middle.
        .frame(height: isCollection ? viewModel.collectionPlacement?.screenSize.height : nil)
        .background(alignment: .leading) {
            if let placement = viewModel.collectionPlacement { collectionBackdrop(placement) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { minX in
            if isCollection { viewModel.rowPlaced(atX: minX) }
        }
        // Up and Down always reach the row, focusing its nearest poster, even where none is directly
        // above or below.
        .focusSection()
        // Posters stay posters, whichever layer the browsing view is in.
        .environment(\.viewState, .root)
    }

    private func poster(for item: MediaItem) -> some View {
        let card = viewModel.card(for: item)
        let size = viewModel.posterSize(of: card)
        return Button {
            browsing.select(item, in: viewModel)
        } label: {
            // Its trailer plays in it until the row opens, then in the open card.
            MediaCardView(viewModel: card, hostsTrailer: !isOpen)
                .frame(width: size.width, height: size.height)
                .posterLift(size: size, isEnabled: liftsPosters)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    viewModel.posterMoved(item.id, to: frame)
                }
        }
        .buttonStyle(MediaCardButtonStyle())
        .opacity(isOpen ? 0 : 1)
        .focused(focus, equals: .poster(item.id, group: viewModel.id))
        .accessibilityIdentifier("browse.poster")
        // Its name, after its place in a ranking ("Number 3, Dune"), which the poster draws.
        .accessibilityLabel(card.posterLabel)
        // "Request Movie", "Requested", "Downloading" and the like, for a movie beyond the server, as its
        // poster says.
        .accessibilityValue(card.requestLabel ?? "")
    }

    /// A collection's backdrop, from one edge of the screen to the other, darkened toward the leading
    /// side, where its description is. It's as big as the screen and stays where it is on the screen as
    /// the page scrolls, the row's section showing it as it scrolls into view and covering it again as it
    /// scrolls away (the owner's ask: "the backdrop covers the entire window and as you scroll the
    /// collection row into view the collection row reveals that backing"): offset by as far as the
    /// section's top is from the screen's, on every frame, without building anything again
    /// (`visualEffect`). Drawn only while the row draws its posters, like them: further from focus, a
    /// plain dark band.
    private func collectionBackdrop(_ placement: RelatedMediaGroupViewModel.CollectionPlacement) -> some View {
        Color.clear
            .frame(width: placement.screenSize.width)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .top) {
                ZStack {
                    Color.black.opacity(Metrics.collectionBandOpacity)
                    if drawsPosters, let url = viewModel.collectionBackdropURL {
                        RemoteImageView(url: url) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } placeholder: {
                            Color.clear
                        }
                    }
                    LinearGradient(stops: Metrics.collectionScrim, startPoint: .leading, endPoint: .trailing)
                }
                .frame(width: placement.screenSize.width, height: placement.screenSize.height)
                .clipped()
                .visualEffect { content, proxy in
                    content.offset(y: -proxy.frame(in: .global).minY)
                }
            }
            // Only its section shows it.
            .clipped()
            .offset(x: -placement.rowMinX)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Where a poster beyond those drawn goes, until focus comes near it: space of its size, so the row
    /// lays out just as it would.
    private func standIn(for item: MediaItem) -> some View {
        let size = viewModel.posterSize(of: viewModel.card(for: item))
        return Color.clear
            .frame(width: size.width, height: size.height)
    }
}

extension RelatedMediaGroupPosterView {
    /// Where the row scrolls when tvOS scrolls it to show what gets focus: see
    /// `RelatedMediaGroupViewModel.scrollTarget(for:)`.
    struct ScrollBehavior: ScrollTargetBehavior {
        let viewModel: RelatedMediaGroupViewModel

        func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
            target.rect = viewModel.scrollTarget(for: target.rect)
        }
    }
}
