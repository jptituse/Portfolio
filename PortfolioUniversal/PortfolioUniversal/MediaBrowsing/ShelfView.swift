import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A row of posters under its title, scrolled sideways by a swipe, a trackpad or a scroll wheel, each
/// stopping on a poster's edge. A poster widening under the pointer past the row's edge scrolls into view
/// as it widens, as on the TV: the row is pushed along by an offset in the very animation that widens it,
/// and once that has settled, the row scrolls as far instead, at once, the offset going in the same
/// update, so nothing moves. Scrolled as it widened (`ScrollPosition` in an animation), the scroll was
/// dropped, on a Mac, as the row's width changed under it; at once, it lands.
///
/// It lands on a poster's edge, as a scroll by hand does, wherever that leaves the pointer on the card,
/// else as little as it takes (`offset(showingWhole:)`): always as little, the row rested partway
/// through a poster after some widenings and not others (the owner saw both). Narrowing back near the
/// row's end, where the row would be past its end once narrow, it scrolls there at once and is pushed
/// back by as much, which goes in the narrowing's animation (`narrowed()`): left to the scroll view, it
/// jumped there as the row's width changed.
///
/// It draws its posters as far as it has been scrolled and `postersDrawnAhead` past it, the rest being
/// space of their own size, as the TV's rows do, so it lays out exactly as it would. A lazy stack made
/// only the posters in view, so those the push brought in from past the edge showed blank until the
/// row scrolled, and flickered in (the owner saw it).
struct ShelfView: View {
    let title: String
    let cards: [MediaCardViewModel]
    var style = RelatedMediaGroup.Style.posters
    /// Whether its cards are wide, showing their landscape art and logo, as Continue Watching's are.
    var isWide = false
    /// Whether selecting a card plays it rather than opening its page, as Continue Watching's do.
    var playsOnSelect = false
    /// Whether its cards play their trailers as they expand under the pointer.
    var playsTrailers = true

    @Environment(\.cardExpansion) private var expansion
    @State private var position = ScrollPosition()
    /// The last poster drawn; the rest are space of their own size.
    @State private var drawnThrough = Metrics.postersDrawnFirst
    /// How far the row is pushed along as a poster widens past its edge, until it scrolls as far.
    @State private var shift: CGFloat = 0
    /// What shows of the row, unobserved, so scrolling doesn't draw the row again.
    @State private var viewport = Viewport()

    final class Viewport {
        var rect = CGRect.zero
        /// Where the row scrolled to show a poster widened, which isn't moved to a poster's edge, until
        /// it's scrolled by hand.
        var placing: CGFloat?
        /// Swapping the push for a scroll, once a widening has settled.
        var settling: Task<Void, Never>?
        /// Where the pointer is across the row, while it's over it.
        var pointerX: CGFloat?
    }

    init(title: String, cards: [MediaCardViewModel], style: RelatedMediaGroup.Style = .posters) {
        self.title = title
        self.cards = cards
        self.style = style
        isWide = style == .inProgress
    }

    init(_ shelf: ShelfViewModel) {
        self.init(title: shelf.group.title, cards: shelf.cards, style: shelf.group.style)
        isWide = shelf.showsWideCards
        playsOnSelect = shelf.playsOnSelect
        playsTrailers = shelf.playsTrailers
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            Text(title)
                .font(.app(.title2))
                .bold()
                .padding(.horizontal, Metrics.margin)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(Array(cards.enumerated()), id: \.element.item.id) { index, card in
                        if index <= drawnThrough {
                            PosterView(card: card, height: height, isWide: isWide, playsOnSelect: playsOnSelect, playsTrailer: playsTrailers)
                        } else {
                            Color.clear
                                .frame(width: PosterView.width(of: card, height: height, isWide: isWide), height: height)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, Metrics.liftRoom)
                .offset(x: -shift)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(ScrollBehavior(viewport: viewport))
            .scrollClipDisabled()
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGRect.self, of: { CGRect(origin: $0.contentOffset, size: $0.containerSize) }) { _, shown in
                viewport.rect = shown
            }
            .onScrollGeometryChange(for: Int.self, of: { [stops = stops(widening: nil).stops] geometry in
                Self.lastPoster(at: geometry.contentOffset.x + geometry.containerSize.width, of: stops)
            }) { _, last in
                if last + Metrics.postersDrawnAhead > drawnThrough { drawnThrough = last + Metrics.postersDrawnAhead }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { viewport.placing = nil }
            }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let location): viewport.pointerX = location.x
                case .ended: viewport.pointerX = nil
                }
            }
            .onChange(of: widenedHere) { widenedBefore, widened in
                if let widened {
                    widen(widened)
                } else if widenedBefore != nil {
                    narrowed()
                }
            }
        }
    }

    /// Pushes the row along as `id`'s poster widens past its edge, then scrolls it as far.
    private func widen(_ id: MediaItem.ID) {
        guard let offset = offset(showingWhole: id) else { return }
        let distance = offset - viewport.rect.minX
        withAnimation(CardExpansionViewModel.Metrics.grow) { shift = distance }
        // Once it has settled: its completion, asked of `withAnimation` here, never came.
        viewport.settling?.cancel()
        viewport.settling = Task {
            try? await Task.sleep(for: CardExpansionViewModel.Metrics.growDuration)
            guard !Task.isCancelled else { return }
            viewport.settling = nil
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                shift = 0
                viewport.placing = offset
                position.scrollTo(x: offset)
            }
        }
    }

    /// The widened poster has started narrowing back: a push not yet swapped for a scroll goes back with
    /// it, and a row that would be past its end once narrow scrolls to its end at once, pushed back by as
    /// much, which goes with the narrowing.
    private func narrowed() {
        if let settling = viewport.settling {
            settling.cancel()
            viewport.settling = nil
            withAnimation(CardExpansionViewModel.Metrics.shrink) { shift = 0 }
            return
        }
        let end = stops(widening: nil).end
        let current = viewport.rect.minX
        guard current > end + 0.5 else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            viewport.placing = end
            position.scrollTo(x: end)
            shift = current - end
        }
        // Once the push has been drawn, a frame on, it goes with the narrowing: changed in the same
        // update, it would animate from nothing.
        Task {
            try? await Task.sleep(for: Metrics.frame)
            withAnimation(CardExpansionViewModel.Metrics.shrink) { shift = 0 }
        }
    }

    /// Where the row stops with each poster at its leading edge, with `widening`'s poster widened, and
    /// where it ends.
    private func stops(widening index: Int?) -> (stops: [CGFloat], widths: [CGFloat], end: CGFloat) {
        var widths = cards.map { PosterView.width(of: $0, height: height, isWide: isWide) }
        if let index {
            widths[index] = ExpandedCardLayout.size(forPoster: CGSize(width: widths[index], height: height)).width
        }
        var stops: [CGFloat] = []
        var leading: CGFloat = 0
        for width in widths {
            stops.append(leading)
            leading += width + spacing
        }
        let end = max(leading - spacing + Metrics.margin * 2 - viewport.rect.width, 0)
        return (stops, widths, end)
    }

    /// The last poster any of which shows with the row showing up to `trailing`.
    nonisolated private static func lastPoster(at trailing: CGFloat, of stops: [CGFloat]) -> Int {
        max(0, (stops.lastIndex { $0 < trailing } ?? 0))
    }

    /// Where the row scrolls to show all of `id`'s poster widened, with the row's margin beside it: the
    /// first poster's edge that does, where the card's end stays `pointerClearance` past the pointer, so
    /// the row rests as a scroll by hand leaves it, else as little as it takes, so the card stays under
    /// the pointer; nil where it shows already. `scrollTo(id:)` didn't move the row (on a Mac).
    private func offset(showingWhole id: MediaItem.ID) -> CGFloat? {
        guard let index = cards.firstIndex(where: { $0.item.id == id }) else { return nil }
        let (stops, widths, end) = stops(widening: index)
        let shown = viewport.rect
        let cardLeading = stops[index]
        let cardTrailing = cardLeading + widths[index] + Metrics.margin * 2
        if cardLeading < shown.minX { return cardLeading }
        guard cardTrailing > shown.maxX else { return nil }
        let least = min(cardTrailing - shown.width, end)
        // As far as the row can go with the pointer, where it is across the row, still on the card.
        let most = viewport.pointerX.map { Metrics.margin + cardLeading + widths[index] - Metrics.pointerClearance - $0 } ?? least
        let edge = stops.first { $0 >= least - 0.5 && $0 <= min(most, cardLeading) }
        return min(edge ?? least, end)
    }

    /// Stops scrolls at a poster's edge (`.viewAligned`), but for the row's own scroll to show a poster
    /// widened, which would otherwise go on to the next poster's edge, moving the card from under the
    /// pointer.
    struct ScrollBehavior: ScrollTargetBehavior {
        let viewport: Viewport

        func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
            if let placing = viewport.placing, abs(target.rect.minX - placing) < 1 { return }
            ViewAlignedScrollTargetBehavior().updateTarget(&target, context: context)
        }
    }

    /// The poster of this row that has widened under the pointer, if any.
    private var widenedHere: MediaItem.ID? {
        guard let expanded = expansion?.expanded, expanded.isGrown, cards.contains(where: { $0 === expanded.card }) else { return nil }
        return expanded.card.item.id
    }

    private var height: CGFloat {
        PosterStyle.height(for: isWide ? .inProgress : style)
    }

    private var spacing: CGFloat {
        style == .ranked ? Metrics.spacing * Metrics.rankedSpacingScale : Metrics.spacing
    }
}

extension ShelfView {
    struct Metrics {
        // Roomier at the owner's ask ("a bit more spacing to make things feel more relaxed"), from 4, 16
        // and 20 everywhere; the amounts mine.
        static let titleSpacing: CGFloat = 8
        static let spacing: CGFloat = 22
        static let rankedSpacingScale: CGFloat = 2
        /// Where the page's content starts from its edges, every page's, lined up with the rows.
        static var margin: CGFloat {
            #if os(macOS)
            32
            #else
            24
            #endif
        }
        /// Room above and below the posters for one to lift under the pointer.
        static let liftRoom: CGFloat = 12
        /// How many posters past those in view are drawn, so they're there as the row scrolls or is
        /// pushed along (mine).
        static let postersDrawnAhead = 8
        /// How many are drawn before the row has said what's in view: as many as a Mac's widest screen
        /// shows, and more (mine).
        static let postersDrawnFirst = 20
        /// About a frame.
        static let frame = Duration.milliseconds(17)
        /// How far inside the widened card's end the pointer stays as the row lands on a poster's edge
        /// (mine).
        static let pointerClearance: CGFloat = 40
    }
}
