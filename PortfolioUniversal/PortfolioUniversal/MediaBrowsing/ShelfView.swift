import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A row of posters under its title, scrolled sideways by a swipe, a trackpad or a scroll wheel, each
/// stopping on a poster's edge. A poster widening under the pointer widens about the pointer: the row
/// moves so the card's middle ends under it (the owner's ask: "wherever the mouse is should become the
/// center of a poster after it's done expanding"), as far as all of the card still shows, so near the
/// row's edges it widens toward the other side (`widenedOffset(cardLeading:width:pointerX:shown:end:)`).
/// The row is pushed along by an offset in the very animation that widens it, and once that has settled,
/// the row scrolls as far instead, at once, the offset going in the same update, so nothing moves.
/// Scrolled as it widened (`ScrollPosition` in an animation), the scroll was dropped, on a Mac, as the
/// row's width changed under it; at once, it lands.
///
/// **Narrowing back, it keeps the side the pointer left it by where it is** (the owner's ask: "if the
/// cursor exits left if possible collapse anchoring the poster left, if the cursor exits right if
/// possible collapse anchoring poster right, up or down collapse anchoring at the center if possible",
/// after moving the pointer between posters on an iPad "looks really bad"): left by its leading edge, the
/// row stays and what's after it closes up; by its trailing edge, the row moves back by all it narrows, so
/// the poster after it stays under the pointer; up or down, by half, its middle staying; as far as the row
/// goes either way (`narrowedOffset(current:narrowing:leaving:)`), so the first poster left by its
/// trailing edge narrows toward its leading one, and the last left by its leading edge toward its
/// trailing one (`narrowedScroll(to:end:)`). Anchored by its leading edge
/// alone, as it was, the poster after it slid in under the pointer as it narrowed, so the pointer was on
/// another poster than the one it went to. Which edge is read from where the row last saw the pointer
/// against the card (`edge(leaving:pointer:)`). Where the row moves, it's pushed there in the narrowing's
/// animation, with room past its end as long as the poster narrows, so the scroll view never pulls it
/// back as its content gets shorter, and once that has settled it scrolls there instead, as a widening's
/// push does (`narrowed(_:)`). A card narrowing back before its widening's push has become a scroll goes
/// back with the push instead, to where the row was.
///
/// It draws its posters as far as it has been scrolled and `postersDrawnAhead` past it, the rest being
/// space of their own size, as the TV's rows do, so it lays out exactly as it would. A lazy stack made
/// only the posters in view, so those the push brought in from past the edge showed blank until the
/// row scrolled, and flickered in (the owner saw it).
///
/// On Home, a special section's posters, a ranking's and a collection's, are half as tall as the window
/// (`windowSize`; the owner's ask: "let's make the posters 50% height instead of 60"), never shorter than
/// an ordinary row's (mine). Home loads each collection's backdrop ahead, at the very size
/// its row asks for it (`backdropURL(of:images:windowSize:scale:)`), so it's there as the row scrolls in
/// (the owner's asks: "Scrolling is now choppy when loading the collection backdrops, we should pre-load
/// them", then "we should be preloading the backdrops more proactively").
///
/// A collection's row (#107) has no title over it: its section, on Home as tall as the window, shows its
/// collection's backdrop, which stays where it is on the window as Home scrolls (`backdrop(of:)`), and
/// what the collection is is the row's first item, half as wide as what shows of the row (the owner's
/// ask: "the width should be at least 50% of the window"; what shows past the sidebar, mine), before its
/// posters (`leadingRoom`), scrolling with them. Where that's too narrow for it (`CollectionPlacement`),
/// as on an iPhone upright or a small window on a Mac, it goes above the posters instead (mine, then the
/// owner's ask for a Mac), as its logo or name alone, centered (the owner's ask), and on Home with as much
/// room above it as between it and the posters and below the posters (the owner's ask: "the spacing
/// between the bottom of the row and the bottom of the posters, between the top of the posters and the
/// bottom of the logo, and between the top of the logo an the top of the row section should be the
/// same"). A
/// collection's row scrolls freely, stopping wherever it's left rather than on a poster's edge (the
/// owner's ask: "Collection rows shouldn't be paginated").
///
/// A poster widens under the pointer only where the row shows all of it widened, with its margins (the
/// owner's ask: "The posters shouldn't expand … unless there's enough width to accommodate"): a tall
/// row's posters, widened to 16:9 at their height, can be wider than the window, as an iPad's upright.
struct ShelfView: View {
    /// Its title over it, if it has one.
    let title: String?
    let cards: [MediaCardViewModel]
    var style = RelatedMediaGroup.Style.posters
    /// Whether its cards are wide, showing their landscape art and logo, as Continue Watching's are.
    var isWide = false
    /// Whether selecting a card plays it rather than opening its page, as Continue Watching's do.
    var playsOnSelect = false
    /// Whether its cards play their trailers as they expand under the pointer.
    var playsTrailers = true
    /// Where a collection's row finds the collection's backdrop and logo.
    var images: (any MediaImageResolver)?
    /// The window's whole size, on Home, under the safe areas too: a collection's row's section is at
    /// least as tall (the owner's ask: "they should occupy the entire height of the window"), its backdrop
    /// as big, and a special section's posters half as tall.
    var windowSize: CGSize?

    @Environment(\.cardExpansion) private var expansion
    @State private var position = ScrollPosition()
    /// The last poster drawn; the rest are space of their own size.
    @State private var drawnThrough = Metrics.postersDrawnFirst
    /// How the row is moved as its posters widen and narrow back.
    @State private var motion = Motion()
    /// What shows of the row, unobserved, so scrolling doesn't draw the row again.
    @State private var viewport = Viewport()
    /// Where a collection's row is, which places its posters and description; nil for any other row.
    @State private var placement: CollectionPlacement?
    /// How much of the row shows across, which decides whether its posters widen (`widens`).
    @State private var shownWidth: CGFloat = 0
    @Environment(\.displayScale) private var displayScale

    /// How the row is moved at rest, between its posters' widening and narrowing back, which move it
    /// through `Viewport.move` instead.
    @Observable
    final class Motion {
        /// Counted on where the row moves other than as the expansion changes a poster, so it's drawn
        /// again.
        var revision = 0
    }

    /// How the row is pushed along and given room as one of its posters widens or narrows back, until
    /// that has settled and it's swapped for a scroll.
    nonisolated struct Move {
        /// Whether its poster widens, rather than narrowing back.
        var widens: Bool
        /// How far the row is pushed along from where it's scrolled.
        var shift: CGFloat = 0
        /// Room past the row's end, as much as a poster narrowing back narrows, so the row's content
        /// doesn't get shorter under where it's scrolled until the push is swapped for a scroll.
        var room: CGFloat = 0
    }

    final class Viewport {
        /// What shows of the row, along it from its leading edge (`shown(in:)`).
        var rect = CGRect.zero
        /// Where the row scrolled to show a poster widened, which isn't moved to a poster's edge, until
        /// it's scrolled by hand.
        var placing: CGFloat?
        /// How the row moves as a poster widens or narrows back, set as the expansion widens or
        /// narrows it, and so read in the very update that changes the poster (`shownMotion`), until it's
        /// swapped for a scroll. Unobserved: kept in the row's own state, observed or not, it moved the
        /// row in an update of its own, and the row's layout then animated a second time from where the
        /// first had got to, so the poster's room in the row widened and narrowed faster than the card
        /// drew itself, and the posters past it went out and back by up to 66 points, the wiggle the owner
        /// saw leaving a poster on the right ("Exiting right looks better but it still wiggles quite a
        /// bit": the poster after it, under the pointer, went 66 points left and back on their iPad, and
        /// the card's room narrowed as 2p − p² of the card's own p in the simulator).
        var move: Move?
        /// Swapping `move` for a scroll, once it has settled.
        var settling: Task<Void, Never>?
        /// Where the pointer is on the row's scroll view, while it's over it.
        var pointer: CGPoint?
        /// Where the row's scroll view is on the window.
        var frame = CGRect.zero
        /// Where its posters are along it, and their cards, as last drawn.
        var layout = PosterSpans()
        var cards: [MediaCardViewModel] = []
        /// Moves the row as one of its posters widens (true) or narrows back (false), as the row is now.
        var moves: ((MediaCardViewModel, Bool) -> Void)?
        /// The poster the row last moved for, and whether it widened.
        var moved: (id: MediaItem.ID, widens: Bool)?

        /// The poster under `point` on the window, if any, which widens once a scroll stops with the pointer
        /// on it (`CardExpansionViewModel.registerShelf(_:cardAt:moves:)`). A wide card doesn't widen.
        func card(at point: CGPoint) -> CardExpansionViewModel.PointedCard? {
            guard !layout.isWide, layout.widens else { return nil }
            let top = frame.minY + Metrics.liftRoom
            guard point.y >= top, point.y < top + layout.height else { return nil }
            // Along the posters, from the first's leading edge, as the row is scrolled and pushed along.
            let x = point.x - frame.minX + rect.minX - Metrics.margin + layout.shift
            guard
                let index = layout.stops.lastIndex(where: { $0 <= x }),
                index <= layout.drawnThrough, index < cards.count,
                x < layout.stops[index] + layout.widths[index]
            else { return nil }
            return CardExpansionViewModel.PointedCard(card: cards[index], playsTrailer: layout.playsTrailers)
        }
    }

    /// Where a row's posters are along it, as drawn.
    nonisolated struct PosterSpans: Equatable {
        var cards: [ObjectIdentifier] = []
        var stops: [CGFloat] = []
        var widths: [CGFloat] = []
        var height: CGFloat = 0
        var drawnThrough = 0
        var shift: CGFloat = 0
        var isWide = false
        var widens = false
        var playsTrailers = false
    }

    init(title: String?, cards: [MediaCardViewModel], style: RelatedMediaGroup.Style = .posters) {
        self.title = title
        self.cards = cards
        self.style = style
        isWide = style == .inProgress
    }

    init(_ shelf: ShelfViewModel, windowSize: CGSize? = nil) {
        self.init(title: shelf.group.title, cards: shelf.cards, style: shelf.group.style)
        self.windowSize = windowSize
        isWide = shelf.showsWideCards
        playsOnSelect = shelf.playsOnSelect
        playsTrailers = shelf.playsTrailers
        images = shelf.images
    }

    var body: some View {
        let collection = collection
        let spreadsAbove = spreadsDescriptionAbove
        VStack(alignment: .leading, spacing: spreadsAbove ? 0 : collection == nil ? Metrics.titleSpacing : Metrics.collectionDescriptionSpacing) {
            if let collection {
                // Above the posters, where it's too narrow for it beside them.
                if let placement, !isSideBySide {
                    if let windowSize {
                        // On Home, with equal room above it, between it and the posters, and below them:
                        // a spacer each, which share what's left alike, and the room the posters leave
                        // for their lift above it too.
                        Spacer(minLength: 0)
                        descriptionAbovePosters(of: collection, in: placement, room: windowSize.height - height)
                            .padding(.top, Metrics.liftRoom)
                        Spacer(minLength: 0)
                    } else {
                        let width = placement.shownWidth - 2 * Metrics.margin
                        description(of: collection, width: width, titleHeight: (height * CollectionRowDescriptionView.Metrics.titleShare).rounded(), isAbovePosters: true)
                            .padding(.leading, placement.leadingInset + Metrics.margin)
                            .padding(.trailing, Metrics.margin)
                            // As wide as the row is offered, as above the posters on Home.
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else if let title {
                Text(title)
                    .font(.app(.title2))
                    .bold()
                    .padding(.horizontal, Metrics.margin)
                    .accessibilityAddTraits(.isHeader)
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: spacing) {
                    // A collection's description, first, half as wide as what shows of the row.
                    if let collection, leadingRoom > spacing {
                        let width = leadingRoom - spacing
                        description(of: collection, width: width, titleHeight: CollectionRowDescriptionView.logoSize(forWidth: width, rowHeight: height).height)
                            .frame(height: height, alignment: .leading)
                    }
                    ForEach(Array(cards.enumerated()), id: \.element.item.id) { index, card in
                        if index <= drawnThrough {
                            PosterView(card: card, height: height, isWide: isWide, playsOnSelect: playsOnSelect, playsTrailer: playsTrailers, widens: widens)
                        } else {
                            Color.clear
                                .frame(width: PosterView.width(of: card, height: height, isWide: isWide), height: height)
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.leading, Metrics.margin)
                .padding(.trailing, Metrics.margin + shownMotion.room)
                .padding(.vertical, Metrics.liftRoom)
                .offset(x: -shownMotion.shift)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(ScrollBehavior(viewport: viewport, snaps: collection == nil))
            .scrollClipDisabled()
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGRect.self, of: Self.shown(in:)) { _, shown in
                viewport.rect = shown
            }
            .onScrollGeometryChange(for: CGFloat.self, of: \.containerSize.width) { _, width in
                shownWidth = width
            }
            // Nil, and false, in any other row, so they never draw the row again.
            .onScrollGeometryChange(for: CollectionPlacement?.self) { [isCollection = collection != nil] geometry in
                isCollection ? CollectionPlacement(geometry) : nil
            } action: { _, placement in
                self.placement = placement
            }
            .onScrollGeometryChange(for: Int.self, of: { [stops = stops(widening: nil).stops] geometry in
                Self.lastPoster(at: Self.shown(in: geometry).maxX, of: stops)
            }) { _, last in
                if last + Metrics.postersDrawnAhead > drawnThrough { drawnThrough = last + Metrics.postersDrawnAhead }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { viewport.placing = nil }
                expansion?.scrollPhaseChanged(of: ObjectIdentifier(viewport), to: phase)
            }
            // Where it is on the window and where its posters are, which find the poster under the pointer
            // as a scroll stops.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                viewport.frame = frame
            }
            .onChange(of: posterSpans, initial: true) { _, spans in
                viewport.layout = spans
                viewport.cards = cards
                viewport.moves = { card, widens in move(for: card, widens: widens) }
            }
            .onAppear {
                expansion?.registerShelf(ObjectIdentifier(viewport)) { [viewport = self.viewport] point in
                    viewport.card(at: point)
                } moves: { [viewport = self.viewport] card, widens in
                    viewport.moves?(card, widens)
                }
            }
            .onDisappear {
                expansion?.unregisterShelf(ObjectIdentifier(viewport))
                viewport.moves = nil
            }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let location): viewport.pointer = location
                case .ended: viewport.pointer = nil
                }
            }
            // What the expansion didn't move the row for as it happened, such as a card taken back at
            // once, or the row no longer showing all of one widened.
            .onChange(of: widenedHere) { widenedBefore, widened in
                if let widened {
                    if viewport.moved?.id != widened || viewport.moved?.widens != true {
                        withAnimation(CardExpansionViewModel.Metrics.grow) {
                            widen(widened)
                            motion.revision += 1
                        }
                    }
                } else if let widenedBefore, viewport.moved?.id != widenedBefore || viewport.moved?.widens != false {
                    withAnimation(CardExpansionViewModel.Metrics.shrink) {
                        narrowed(widenedBefore)
                        motion.revision += 1
                    }
                }
            }
            if spreadsAbove {
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, collection == nil || spreadsAbove ? 0 : Metrics.collectionPadding)
        // Its posters in the middle of a section as tall as the window, on Home, or with its description
        // above them, the section exactly that tall, for the spacers to share.
        .frame(minHeight: collection == nil || spreadsAbove ? nil : windowSize?.height)
        .frame(height: spreadsAbove ? windowSize?.height : nil)
        .background {
            if let collection { backdrop(of: collection) }
        }
        // Light on the collection's darkened backdrop, in either appearance.
        .environment(\.colorScheme, collection == nil ? colorScheme : .dark)
    }

    @Environment(\.colorScheme) private var colorScheme

    /// What a collection's row says of it, for a collection's row.
    private var collection: CollectionRowDescription? {
        guard case .collection(let collection) = style else { return nil }
        return CollectionRowDescription(collection: collection, items: cards.map(\.item))
    }

    /// How far into the row its first poster starts: in a collection's, past its description, half as
    /// wide as what shows of the row past what's under the sidebar, and the space after it; nothing in any
    /// other row, or where the description goes above the posters. Every position along the row counts it
    /// (`stops(widening:)`).
    private var leadingRoom: CGFloat {
        guard collection != nil, let placement, isSideBySide else { return 0 }
        return descriptionWidth(in: placement) + spacing
    }

    /// Whether a collection's description goes beside its posters rather than above them.
    private var isSideBySide: Bool {
        placement?.isSideBySide(postersOfHeight: height) ?? false
    }

    /// Whether a collection's description goes above its posters on Home, where its section shares out
    /// the room around them alike.
    private var spreadsDescriptionAbove: Bool {
        collection != nil && windowSize != nil && placement != nil && !isSideBySide
    }

    /// A collection's logo or name above its posters on Home, centered across what shows of the row, as
    /// tall as it's drawn, up to what `room`, what the posters leave of its section, allows.
    private func descriptionAbovePosters(of collection: CollectionRowDescription, in placement: CollectionPlacement, room: CGFloat) -> some View {
        let width = placement.shownWidth - 2 * Metrics.margin
        return description(of: collection, width: width, titleHeight: CollectionRowDescriptionView.aboveTitleHeight(inRoom: room), isAbovePosters: true)
            .padding(.leading, placement.leadingInset + Metrics.margin)
            // As wide as the row is offered, whatever the description asks for: it asks for what shows
            // past the scroll view's insets and those insets again, which inside the safe area, as on an
            // iPhone on its side, is wider than the row, so the row widened, which widened what shows,
            // past the width that puts the description beside the posters and back, on every pass for
            // good (seen in the simulator, as the iPhone turned).
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    /// How wide a collection's description is beside its posters: half of what shows of the row.
    private func descriptionWidth(in placement: CollectionPlacement) -> CGFloat {
        (placement.shownWidth * Metrics.collectionDescriptionShare).rounded()
    }

    /// A collection's description, `width` wide, its title filling it, up to `titleHeight` tall.
    private func description(of collection: CollectionRowDescription, width: CGFloat, titleHeight: CGFloat, isAbovePosters: Bool = false) -> some View {
        let logo = CGSize(width: width, height: titleHeight)
        return CollectionRowDescriptionView(
            description: collection,
            logoURL: collection.logoURL(from: images, pixelSize: RemoteImageViewModel.requestSize(for: logo, scale: displayScale)),
            width: width,
            titleHeight: titleHeight,
            isAbovePosters: isAbovePosters,
            logoFit: windowSize.map { LogoFit(share: CollectionRowDescriptionView.Metrics.logoShare, of: $0) }
        )
    }

    /// A collection's backdrop, from one side of the window to the other, under the safe areas at its
    /// sides too (the sidebar, an iPhone's controls on its side: the owner saw it stop short of them on an
    /// iPhone Duo), darkened toward the leading side, where its description is.
    ///
    /// On Home it's as big as the window and stays where it is on the window as Home scrolls, its section
    /// showing it as it scrolls into view and covering it again as it scrolls away (the owner's ask: "the
    /// backdrop covers the entire window and as you scroll the collection row into view the collection
    /// row reveals that backing"; `staysAtScrollViewTop(isEnabled:)`). Without the window's height, it
    /// fills the section and scrolls with it.
    private func backdrop(of collection: CollectionRowDescription) -> some View {
        let windowHeight = windowSize?.height
        let size = windowSize ?? CGSize(
            width: placement?.width ?? 0,
            height: height + 2 * (Metrics.liftRoom + Metrics.collectionPadding)
        )
        return Color.clear
            .overlay(alignment: .top) {
                ZStack {
                    Color.black.opacity(Metrics.collectionBandOpacity)
                    if let url = Self.backdropURL(of: collection, images: images, size: size, scale: displayScale) {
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
                .frame(height: windowHeight)
                .clipped()
                .staysAtScrollViewTop(isEnabled: windowHeight != nil)
            }
            // Only its section shows it.
            .clipped()
            .ignoresSafeArea(.container, edges: .horizontal)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Where `collection`'s backdrop is, at the size its row on Home asks for it in a window `windowSize`
    /// big, which Home loads ahead.
    static func backdropURL(of collection: CollectionRowDescription, images: (any MediaImageResolver)?, windowSize: CGSize, scale: CGFloat) -> URL? {
        backdropURL(of: collection, images: images, size: windowSize, scale: scale)
    }

    private static func backdropURL(of collection: CollectionRowDescription, images: (any MediaImageResolver)?, size: CGSize, scale: CGFloat) -> URL? {
        guard size.width > 0, size.height > 0 else { return nil }
        return collection.backdropURL(from: images, pixelSize: RemoteImageViewModel.requestSize(for: size, scale: scale))
    }

    /// Moves the row as `card`, if it's one of its posters, widens or narrows back, in the very animation
    /// that widens or narrows it (`CardExpansionViewModel.registerShelf(_:cardAt:moves:)`).
    private func move(for card: MediaCardViewModel, widens: Bool) {
        guard self.widens, cards.contains(where: { $0 === card }) else { return }
        let id = card.item.id
        viewport.moved = (id, widens)
        if widens {
            widen(id)
        } else {
            narrowed(id)
        }
    }

    /// How the row is moved now: as a poster widens or narrows back, else as it rests.
    private var shownMotion: Move {
        _ = motion.revision
        return viewport.move ?? Move(widens: false)
    }

    /// Pushes the row along as `id`'s poster widens past its edge, or from where a narrowing's push had
    /// got to, then scrolls it as far. Called in the animation that widens the poster.
    private func widen(_ id: MediaItem.ID) {
        let now = shownMotion
        let shown = viewport.rect.minX + now.shift
        guard let offset = offset(showingWhole: id, from: shown) ?? (now.shift == 0 ? nil : shown) else { return }
        viewport.move = Move(widens: true, shift: offset - viewport.rect.minX, room: now.room)
        // Once it has settled: its completion, asked of `withAnimation` here, never came.
        settle(after: CardExpansionViewModel.Metrics.growDuration, scrollingTo: offset)
    }

    /// `id`'s poster has started narrowing back, in the animation that narrows it: a push not yet
    /// swapped for a scroll goes back with it, and otherwise the row is pushed so the edge the pointer
    /// left it by stays where it is, as far as the row goes (`narrowedScroll(to:end:)`), with as much room
    /// past its end as the poster narrows; once it has settled, the push and the room are swapped for a
    /// scroll at once, as a widening's push is.
    ///
    /// Scrolled at once as it started narrowing, with a push easing away to make up for it, the scroll
    /// showed a frame before the push did, which then went the wrong way or never showed, so the row
    /// jumped 149 points and back (seen in the simulator, frame by frame, from a task and from an
    /// update alike; the owner saw it on an iPad: "Exiting right still always twitches").
    private func narrowed(_ id: MediaItem.ID) {
        let now = shownMotion
        if now.widens {
            viewport.move = Move(widens: false, room: now.room)
            settle(after: CardExpansionViewModel.Metrics.shrinkDuration, scrollingTo: nil)
            return
        }
        let scroll = viewport.rect.minX
        let current = scroll + now.shift
        let narrow = stops(widening: nil)
        var place = Self.narrowedScroll(to: current, end: narrow.end)
        var narrowing: CGFloat = 0
        if let index = cards.firstIndex(where: { $0.item.id == id }) {
            let wide = stops(widening: index)
            narrowing = wide.widths[index] - narrow.widths[index]
            let card = CGRect(x: Metrics.margin + wide.stops[index] - current, y: Metrics.liftRoom, width: wide.widths[index], height: height)
            let edge = Self.edge(leaving: card, pointer: viewport.pointer)
            let offset = Self.narrowedOffset(current: current, narrowing: narrowing, leaving: edge)
            place = Self.narrowedScroll(to: offset, end: narrow.end)
        }
        let scrolls = abs(place - scroll) > 0.5
        guard scrolls || now.shift != 0 else { return }
        viewport.move = Move(widens: false, shift: place - scroll, room: max(now.room, narrowing))
        settle(after: CardExpansionViewModel.Metrics.shrinkDuration, scrollingTo: scrolls ? place : nil)
    }

    /// Once the row's move has settled, after `duration`, scrolls it to `offset` and takes the move away
    /// at once, so nothing moves.
    private func settle(after duration: Duration, scrollingTo offset: CGFloat?) {
        viewport.settling?.cancel()
        viewport.settling = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            viewport.settling = nil
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                viewport.move = nil
                motion.revision += 1
                if let offset {
                    viewport.placing = offset
                    position.scrollTo(x: offset)
                }
            }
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
        var leading = leadingRoom
        for width in widths {
            stops.append(leading)
            leading += width + spacing
        }
        let end = max(leading - spacing + Metrics.margin * 2 - viewport.rect.width, 0)
        return (stops, widths, end)
    }

    /// What shows of the row, along it from its leading edge as `ScrollPosition` scrolls it, past what's
    /// under the sidebar on a Mac: the sidebar floats over the page, and the row's scroll view, which runs
    /// under it, starts its content past it (its leading content inset), so at rest its content offset is
    /// minus the sidebar's width. Read from the offset alone, the row took itself to be that much further
    /// back, scrolled that much too far to show a widened poster, and took the card from under a pointer
    /// that hadn't moved, which narrowed it and slid it back under the pointer to widen again, over and
    /// over (the owner saw it; reproduced and checked off screen, with a pointer of its own).
    nonisolated private static func shown(in geometry: ScrollGeometry) -> CGRect {
        CGRect(
            x: geometry.contentOffset.x + geometry.contentInsets.leading,
            y: geometry.contentOffset.y + geometry.contentInsets.top,
            width: geometry.containerSize.width,
            height: geometry.containerSize.height
        )
    }

    /// The last poster any of which shows with the row showing up to `trailing`.
    nonisolated private static func lastPoster(at trailing: CGFloat, of stops: [CGFloat]) -> Int {
        max(0, (stops.lastIndex { $0 < trailing } ?? 0))
    }

    /// Where the row scrolls as `id`'s poster widens, from showing its posters from `shown` along, nil
    /// where it stays.
    private func offset(showingWhole id: MediaItem.ID, from shown: CGFloat) -> CGFloat? {
        guard let index = cards.firstIndex(where: { $0.item.id == id }) else { return nil }
        let (stops, widths, end) = stops(widening: index)
        var rect = viewport.rect
        rect.origin.x = shown
        return Self.widenedOffset(cardLeading: stops[index], width: widths[index], pointerX: viewport.pointer?.x, shown: rect, end: end)
    }

    /// Which end of `card` the pointer left it by, where the row last saw it, `pointer`, both on the row's
    /// scroll view: past its leading or trailing edge more than past its top or bottom, that one; past its
    /// top or bottom, or gone from the row, neither (nil). Seen still over the card, as when the pointer's
    /// last move before it left hasn't reached the row yet, the edge it's nearest.
    nonisolated static func edge(leaving card: CGRect, pointer: CGPoint?) -> HorizontalEdge? {
        guard let pointer else { return nil }
        let pastEnds = max(card.minX - pointer.x, pointer.x - card.maxX, 0)
        let pastTopOrBottom = max(card.minY - pointer.y, pointer.y - card.maxY, 0)
        if pastEnds > 0 || pastTopOrBottom > 0 {
            guard pastEnds > pastTopOrBottom else { return nil }
            return pointer.x < card.minX ? .leading : .trailing
        }
        let toLeading = pointer.x - card.minX
        let toTrailing = card.maxX - pointer.x
        let toTopOrBottom = min(pointer.y - card.minY, card.maxY - pointer.y)
        guard min(toLeading, toTrailing) < toTopOrBottom else { return nil }
        return toLeading <= toTrailing ? .leading : .trailing
    }

    /// Where the row's posters go, from `current`, as a poster narrows back by `narrowing`, so the edge
    /// the pointer left it by, `edge`, stays where it is: its leading edge, so the row stays; its trailing
    /// edge, the row moving back by all it narrows; neither, as up or down, its middle, by half. It can
    /// be past the row's start or end, which the row goes no further than (`narrowedScroll(to:end:)`).
    nonisolated static func narrowedOffset(current: CGFloat, narrowing: CGFloat, leaving edge: HorizontalEdge?) -> CGFloat {
        let kept: CGFloat = switch edge {
        case .leading: 0
        case .trailing: 1
        case nil: 0.5
        }
        return current - narrowing * kept
    }

    /// Where the row scrolls to get its posters to `offset` as a poster narrows back: as far as it goes,
    /// from its start to its end once narrow, `end`. So the first poster left by its trailing edge narrows
    /// toward its leading one, the posters after it sliding along under the pointer, and the last left by
    /// its leading edge toward its trailing one, those before it sliding along (the owner's ask: "if you
    /// expand the first poster in a row then exit right to the next poster and just move the mouse
    /// continuously then the leading card is in an overscrolled state. we should in that case shirnk the
    /// poster anchoring left. Same principle applies to trailing and the last poster going out to the
    /// left").
    ///
    /// The posters sliding under the pointer can leave it on a poster past the one it went to, which then
    /// widens. To keep what was under the pointer put, they were held past the row's start or end (after
    /// the owner's "if you hover the first item on a row and exit right the original issue is even
    /// worse", from before the row moved in the very update that narrows the card, `Viewport.move`), and
    /// the row showed empty room before its first poster, or after its last, for as long as the pointer
    /// stayed in it. The owner's call since: "that should not cause the glitches that were seeing before
    /// (it's fixed now)".
    nonisolated static func narrowedScroll(to offset: CGFloat, end: CGFloat) -> CGFloat {
        min(max(offset, 0), end)
    }

    /// Where the row scrolls as a poster widens to `width`, its leading edge `cardLeading` along the
    /// posters, with the pointer `pointerX` across the row and the row showing `shown`, nil where it
    /// stays: its middle under the pointer, as far as that shows all of it with the row's margin either
    /// side, else as little as shows all of it; but never so far that the pointer would be off it,
    /// `pointerClearance` in from either end, and within the row, from its start to `end`.
    ///
    /// The pointer stays on the card even where that leaves some of it past the row's edge: there, the
    /// card moved out from under the pointer, narrowed back, and widened again at once as the pointer came
    /// back onto it, over and over (the owner saw it), wherever the pointer was within the margin and
    /// `pointerClearance` of the row's edge, as on a poster partly past it. Without a pointer, as a scroll
    /// stopping, it moves only as far as shows all of it.
    static func widenedOffset(cardLeading leading: CGFloat, width: CGFloat, pointerX: CGFloat?, shown: CGRect, end: CGFloat) -> CGFloat? {
        let margin = Metrics.margin
        var target = pointerX.map { margin + leading + width / 2 - $0 } ?? shown.minX
        target = min(max(target, leading + width + 2 * margin - shown.width), leading)
        if let pointerX {
            target = min(max(target, margin + leading + Metrics.pointerClearance - pointerX), margin + leading + width - Metrics.pointerClearance - pointerX)
        }
        target = min(max(target, 0), end)
        return abs(target - shown.minX) > 0.5 ? target : nil
    }

    /// Stops scrolls at a poster's edge (`.viewAligned`) where it `snaps`, but for the row's own scroll to
    /// show a poster widened, which would otherwise go on to the next poster's edge, moving the card from
    /// under the pointer. A collection's row doesn't snap: it stops wherever it's left.
    struct ScrollBehavior: ScrollTargetBehavior {
        let viewport: Viewport
        let snaps: Bool

        func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
            guard snaps else { return }
            if let placing = viewport.placing, abs(target.rect.minX - placing) < 1 { return }
            ViewAlignedScrollTargetBehavior().updateTarget(&target, context: context)
        }
    }

    /// Where its posters are along it, as drawn, the one widened at its width.
    private var posterSpans: PosterSpans {
        let widened = widenedHere.flatMap { id in cards.firstIndex { $0.item.id == id } }
        let (stops, widths, _) = stops(widening: widened)
        return PosterSpans(
            cards: cards.map(ObjectIdentifier.init),
            stops: stops,
            widths: widths,
            height: height,
            drawnThrough: drawnThrough,
            shift: shownMotion.shift,
            isWide: isWide,
            widens: widens,
            playsTrailers: playsTrailers
        )
    }

    /// Whether its posters widen under the pointer: only where the row shows all of one widened to 16:9 at
    /// its height, with the row's margins either side.
    private var widens: Bool {
        Self.widens(postersOfHeight: height, inRowShowing: shownWidth)
    }

    static func widens(postersOfHeight height: CGFloat, inRowShowing shownWidth: CGFloat) -> Bool {
        let widened = ExpandedCardLayout.size(forPoster: CGSize(width: 0, height: height)).width
        return widened + 2 * Metrics.margin <= shownWidth
    }

    /// The poster of this row that has widened under the pointer, if any.
    private var widenedHere: MediaItem.ID? {
        guard widens, let expanded = expansion?.expanded, expanded.isGrown, cards.contains(where: { $0 === expanded.card }) else { return nil }
        return expanded.card.item.id
    }

    private var height: CGFloat {
        if style.hasLargePosters, let windowSize {
            return PosterStyle.specialSectionHeight(inWindowOfHeight: windowSize.height)
        }
        return PosterStyle.height(for: isWide ? .inProgress : style)
    }

    private var spacing: CGFloat {
        style.hasLargePosters ? Metrics.spacing * Metrics.rankedSpacingScale : Metrics.spacing
    }
}

extension ShelfView {
    /// Where a collection's row is: what's under the sidebar at its leading side, and how wide it is.
    nonisolated struct CollectionPlacement: Equatable {
        /// How far in from the row's leading edge its content starts: past the sidebar, which floats
        /// over the page on a Mac, and the safe area.
        let leadingInset: CGFloat
        /// The row's whole width, under the sidebar too.
        let width: CGFloat
        /// How much of it shows past the sidebar and the safe area: the scroll view's container, which
        /// leaves out its content insets (measured on a Mac: 1,293 points of a 1,437-point row beside a
        /// 144-point sidebar).
        let shownWidth: CGFloat

        init(leadingInset: CGFloat, width: CGFloat, shownWidth: CGFloat) {
            self.leadingInset = leadingInset
            self.width = width
            self.shownWidth = shownWidth
        }

        init(_ geometry: ScrollGeometry) {
            leadingInset = geometry.contentInsets.leading
            shownWidth = geometry.containerSize.width
            width = geometry.containerSize.width + geometry.contentInsets.leading + geometry.contentInsets.trailing
        }

        /// Whether its description fits beside its posters `height` tall, in half of what shows of the
        /// row: 350 points for it at the least, and the half beside it at least as wide as the posters
        /// are tall, a poster and a half (mine). An iPhone upright, an iPad upright and a small window on a
        /// Mac have it above them (the owner's ask: "When the window is small enough on macOS you should
        /// also do the row header at the top").
        func isSideBySide(postersOfHeight height: CGFloat) -> Bool {
            shownWidth >= max(Self.sideBySideWidth, height / Self.sideBySidePosterShare)
        }
        static let sideBySideWidth: CGFloat = 700
        /// How much of what shows of the row the posters' height can be, at the most, beside the
        /// description.
        static let sideBySidePosterShare: CGFloat = 0.5
    }
}

extension ShelfView {
    struct Metrics {
        // Roomier at the owner's ask ("a bit more spacing to make things feel more relaxed"), from 4, 16
        // and 20 everywhere; the amounts mine.
        static let titleSpacing: CGFloat = 8
        static let spacing: CGFloat = 22
        static let rankedSpacingScale: CGFloat = 2
        /// Where the page's content starts from its edges, every page's, lined up with the rows, inside
        /// its scroll views, which still run to the edges: 40 on a Mac, 32 on an iPad and 28 on an iPhone,
        /// from 32 and 24 (the owner's ask: "add a bit more padding to the leading and trailing edges of
        /// the content in all views"; the amounts mine).
        static var margin: CGFloat {
            #if os(macOS)
            40
            #else
            UIDevice.current.userInterfaceIdiom == .phone ? 28 : 32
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
        /// How far inside the widened card's ends the pointer stays as the row moves to show it (mine).
        static let pointerClearance: CGFloat = 40

        /// A collection's row (#107): its section reaches this far past the room left for a poster's
        /// lift, above and below, so its backdrop frames the posters (mine).
        static let collectionPadding: CGFloat = 28
        /// Between a collection's description and its posters, where it goes above them (mine).
        static let collectionDescriptionSpacing: CGFloat = 12
        /// How much of what shows of a collection's row its description takes beside its posters.
        static let collectionDescriptionShare: CGFloat = 0.5
        /// Under a collection's backdrop, and all it shows until the backdrop has loaded, or without one.
        static let collectionBandOpacity = 0.6
        /// Over a collection's backdrop, darkest behind its description (mine, as on the TV).
        static let collectionScrim: [Gradient.Stop] = [
            .init(color: .black.opacity(0.8), location: 0),
            .init(color: .black.opacity(0.55), location: 0.3),
            .init(color: .black.opacity(0.2), location: 0.6),
            .init(color: .black.opacity(0.1), location: 1),
        ]
    }
}
