import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An item's actions at the top of its page, as the TV's full-screen card has them: Play, or where the
/// user left off, how far along they are and the time left (`PlayLabelView`), then, as round glass
/// buttons, Start from the Beginning while there's somewhere to resume from, Mark as Watched or
/// Unwatched, the profile's own rating, on its page where the profile may, Find Subtitles or Report
/// Subtitles (#75), which opens its sheet (`FindSubtitlesView`), and Add to My Watchlist. As they come
/// into use, they ask where the item plays from, so Play starts sooner.
///
/// Play is glass in the accent color, as Home's featured item's is (the owner's ask: "make the buttons in
/// the detail and home hero banner the same", liking the banner's: "a different shade of pink … and
/// more glassy"), as are Request and Approve on the pages of what's beyond the server, and as wide as
/// its label, as the banner's is (the owner's ask: "the play button is much larger in the detail view";
/// it took up to 200 points beside the round buttons, 236 on a Mac against the banner's 82).
///
/// Play always shows its whole label's time left (the owner's ask: it was squeezed), and always on one row
/// with the round buttons, all at their full size (the owner's asks, of an iPhone Duo closed: "we also
/// shouldn't put the play button in its own row if it is a resume button. Instead we should remove the
/// progress bar from the button and still show it inline with the others", then, of the buttons a size
/// smaller where that still didn't fit, "making the buttons smaller on the banner actually looks terrible
/// is there a way to make them fit"): where they wouldn't all fit, its bar goes, and where they still
/// wouldn't, the round buttons from the end fold into one more, More (`ellipsis`), a menu of them, as
/// few as make the row fit (mine). On an iPhone Duo closed, with the rating's star, the rating and Add to
/// My Watchlist fold, Play without its bar (seen in the simulator).
///
/// Home's featured item has these very actions (the owner's ask: "the home banner also should have the
/// same description text and controls as the detail page"), where the page has them (the owner's ask: the
/// buttons weren't "in the same position as the ones on the detail view"). It had Info at their end, an
/// "i" opening the item's page, which went (the owner's ask: "let's remove the "i" button in the universal
/// app"): its art opens the page.
struct DetailActionsView: View {
    let card: MediaCardViewModel
    /// Whether to offer finding its subtitles: on its page, not Home's featured item, as on the TV.
    var offersSubtitles = true

    /// Finding its subtitles, once the profile may.
    @State private var subtitleSearch: SubtitleSearchViewModel?
    @State private var showsSubtitles = false

    @Environment(\.playItem) private var play
    @Environment(\.markWatched) private var markWatched
    @Environment(\.preparePlayback) private var preparePlayback
    @Environment(\.profilePreferences) private var preferences
    @Environment(\.subtitleFinding) private var subtitleFinding

    var body: some View {
        let actions = roundActions
        ViewThatFits(in: .horizontal) {
            row(showsProgress: true, actions: actions, folded: 0)
            row(showsProgress: false, actions: actions, folded: 0)
            // Folding one would only swap it for More.
            ForEach(2..<max(actions.count + 1, 2), id: \.self) { folded in
                row(showsProgress: false, actions: actions, folded: folded)
            }
        }
        .controlSize(.actions)
        .onAppear { preparePlayback(card.item) }
        // Offered once the profile may, which is asked once and kept.
        .task(id: card.item.id) {
            guard offersSubtitles, let search = subtitleFinding?.makeSearch(for: card.item) else { return }
            await search.prepare()
            guard !Task.isCancelled else { return }
            subtitleSearch = search.isOffered ? search : nil
        }
        .sheet(isPresented: $showsSubtitles) {
            if let subtitleSearch {
                FindSubtitlesView(search: subtitleSearch)
            }
        }
    }

    /// Play, then `actions` as round buttons, the last `folded` of them in More.
    private func row(showsProgress: Bool, actions: [RoundAction], folded: Int) -> some View {
        let shown = actions.count - min(folded, actions.count)
        return HStack(spacing: Metrics.spacing) {
            playButton(showsProgress: showsProgress)
            Group {
                ForEach(actions.prefix(shown), id: \.self) { action in
                    roundButton(action)
                }
                if shown < actions.count {
                    more(Array(actions.suffix(from: shown)))
                }
            }
            .labelStyle(.roundIcon)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
    }

    /// Play, as wide as its label.
    private func playButton(showsProgress: Bool) -> some View {
        Button {
            play(card.item, from: card.playStart)
        } label: {
            PlayLabelView(card: card, showsProgress: showsProgress)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
    }

    /// The round buttons it has, in order.
    private var roundActions: [RoundAction] {
        var actions: [RoundAction] = []
        if card.canResume { actions.append(.startOver) }
        if card.canMarkWatched { actions.append(.watched) }
        if preferences != nil { actions.append(.rating) }
        if subtitleSearch != nil { actions.append(.subtitles) }
        actions.append(.watchlist)
        return actions
    }

    @ViewBuilder private func roundButton(_ action: RoundAction) -> some View {
        switch action {
        case .startOver:
            Button("Start from the Beginning", systemImage: "arrow.counterclockwise", action: startOver)
                .help("Start from the Beginning")
        case .watched:
            WatchedButton(card: card, action: toggleWatched)
        case .rating:
            if let preferences {
                MediaDetailRatingView(viewModel: MediaDetailRatingViewModel(item: card.item, preferences: preferences))
                    .menuStyle(.button)
            }
        case .subtitles:
            let title = subtitleSearch?.title ?? ""
            Button(title, systemImage: "captions.bubble") { showsSubtitles = true }
                .help(title)
                .accessibilityIdentifier("detail.subtitles")
        case .watchlist:
            // FIXME: Add the item to the user's "My Watchlist" playlist, and show it's there (#39).
            Button("Add to My Watchlist", systemImage: "plus") {}
                .disabled(true)
                .help("Add to My Watchlist")
        }
    }

    /// The round buttons that don't fit, as a menu, in their order.
    private func more(_ actions: [RoundAction]) -> some View {
        Menu {
            ForEach(actions, id: \.self) { action in
                switch action {
                case .startOver:
                    Button("Start from the Beginning", systemImage: "arrow.counterclockwise", action: startOver)
                case .watched:
                    Button(card.watchedActionTitle, systemImage: card.isWatched ? "checkmark.circle.fill" : "checkmark", action: toggleWatched)
                case .rating:
                    if let preferences {
                        MediaDetailRatingMenu(viewModel: MediaDetailRatingViewModel(item: card.item, preferences: preferences))
                    }
                case .subtitles:
                    Button(subtitleSearch?.title ?? "", systemImage: "captions.bubble") { showsSubtitles = true }
                case .watchlist:
                    Button("Add to My Watchlist", systemImage: "plus") {}
                        .disabled(true)
                }
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .help("More")
    }

    private func startOver() {
        play(card.item, from: .beginning)
    }

    private func toggleWatched() {
        Task { await markWatched(!card.isWatched, card.item) }
    }

    private enum RoundAction: Hashable {
        case startOver, watched, rating, subtitles, watchlist
    }
}

extension DetailActionsView {
    struct Metrics {
        static let spacing: CGFloat = 10
    }
}
