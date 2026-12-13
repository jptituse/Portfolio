import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A related media group at rest: a titled, horizontally scrolling row of posters inside the browsing
/// view. Opening the row hands its items over to `RelatedMediaGroupCarouselView`, and the posters hide
/// underneath. Each poster reports where it is, so the cards can grow out of it and land back on it.
struct RelatedMediaGroupPosterView: View {
    let viewModel: RelatedMediaGroupViewModel
    let isOpen: Bool
    var focus: FocusState<BrowsingFocus?>.Binding
    let onSelect: (MediaItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            Text(viewModel.group.title)
                .font(.callout)
                .fontWeight(.semibold)
                // See-through, taking on the colors of the banner or the backdrop behind it.
                .vibrantTitle()
            ScrollViewReader { scroller in
                ScrollView(.horizontal) {
                    // Not lazy: a lazy stack estimates where the posters it isn't drawing are from the ones
                    // it has measured. A wide poster throws that off, and the whole row jumps. Posters
                    // past those drawn are space of their own size instead, so the row lays out exactly.
                    HStack(spacing: viewModel.posterSpacing) {
                        ForEach(Array(viewModel.group.items.enumerated()), id: \.element.id) { index, item in
                            Group {
                                if viewModel.isDrawn(index) {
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
            onSelect(item)
        } label: {
            MediaCardView(viewModel: card)
                .frame(width: size.width, height: size.height)
                .posterLift(size: size)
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
