import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The full text of a tile or column on an item's page, in a panel over it, as the TV app's. Select or
/// Back closes it.
struct MediaDetailPanelView: View {
    let panel: MediaDetailPanel
    let onClose: () -> Void

    var body: some View {
        Frame(title: panel.title, subtitle: panel.subtitle, onClose: onClose) {
            if let text = panel.text {
                Text(text)
                    .font(.callout)
            }
            ForEach(panel.facts) { fact in
                FactView(label: fact.label, value: fact.value)
            }
        }
    }
}

extension MediaDetailPanelView {
    /// The panel itself, around what it holds: the screen dimmed under a panel of material with its
    /// title and, small and gray, its subtitle, as one button that takes focus as it appears, so Select
    /// closes it. The player's Stats open their columns in it too.
    ///
    /// What's too long to fit, such as a long biography, scrolls, at its own size, the panel as tall as
    /// the screen allows. A `ScrollView` of text alone doesn't scroll on tvOS, with nothing in it to take
    /// focus, so focus stops lie down what it holds, `Metrics.scrollStep` apart and too faint to see
    /// (`stops`): Up, Down and swipes move focus along them as tvOS moves focus, and each stop scrolls its
    /// own stretch to the top. Select on any closes it, and Menu does, as before. While there's more
    /// below, its bottom edge fades out, and once it has scrolled, its top edge.
    struct Frame<Content: View>: View {
        let title: String
        var subtitle: String?
        let onClose: () -> Void
        @ViewBuilder let content: Content

        /// Where focus is: the panel, or the stop down what it holds, from 0 at the top, while it scrolls.
        @FocusState private var stop: Int?
        /// How tall what it holds is, and how much of that shows, while it scrolls.
        @State private var contentHeight: CGFloat = 0
        @State private var shownHeight: CGFloat = 0

        var body: some View {
            ZStack {
                Color.black.opacity(Metrics.dimming)
                    .ignoresSafeArea()
                // As it is, unless it's too tall for the screen.
                ViewThatFits(in: .vertical) {
                    // A button, so it takes focus, and Select closes it.
                    Button(action: onClose) {
                        panel { content }
                    }
                    .buttonStyle(MediaCardButtonStyle())
                    .focused($stop, equals: 0)
                    panel { scrolling }
                }
                // Short of the screen's top and bottom, as tall as it gets.
                .padding(.vertical, Metrics.screenMargin)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .defaultFocus($stop, 0)
            .onAppear { stop = 0 }
        }

        private func panel<Body: View>(@ViewBuilder _ body: () -> Body) -> some View {
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                VStack(alignment: .leading, spacing: Metrics.subtitleSpacing) {
                    Text(title)
                        .font(.title3)
                        .bold()
                    if let subtitle {
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                body()
            }
            .padding(Metrics.padding)
            .frame(width: Metrics.width, alignment: .leading)
            .background(.regularMaterial, in: .rect(cornerRadius: Metrics.cornerRadius))
        }

        /// What it holds, too long to fit, scrolling to each stop as focus reaches it.
        private var scrolling: some View {
            ScrollViewReader { reader in
                ScrollView(.vertical) {
                    ZStack(alignment: .topLeading) {
                        stops
                        VStack(alignment: .leading, spacing: Metrics.spacing) {
                            content
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
                    }
                }
                .scrollIndicators(.hidden)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { shownHeight = $0 }
                .mask { edgeFade }
                .onChange(of: stop) { _, stop in
                    guard let stop else { return }
                    withAnimation(Metrics.scroll) { reader.scrollTo(stop, anchor: .top) }
                }
            }
        }

        /// How many stops there are: one at the top, and one for each step on down to the end.
        private var stopCount: Int {
            guard shownHeight > 0, contentHeight > shownHeight else { return 1 }
            return Int(((contentHeight - shownHeight) / Metrics.scrollStep).rounded(.up)) + 1
        }

        /// Focus stops down what it holds, under it, each a step tall, the last to its end: buttons, so
        /// Select on any closes the panel, black at the least a view can show and still take focus.
        private var stops: some View {
            let count = stopCount
            return VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    let height = index < count - 1 ? Metrics.scrollStep : contentHeight - Metrics.scrollStep * CGFloat(count - 1)
                    Button(action: onClose) {
                        Color.black.opacity(Metrics.faintest)
                            .frame(maxWidth: .infinity)
                            .frame(height: max(1, height))
                    }
                    .buttonStyle(MediaCardButtonStyle())
                    .focused($stop, equals: index)
                    .id(index)
                }
            }
            .accessibilityHidden(true)
        }

        /// Its bottom edge fades out while there's more below, and its top edge once it has scrolled, so
        /// no line is cut off sharply at either.
        private var edgeFade: some View {
            let position = stop ?? 0
            return VStack(spacing: 0) {
                LinearGradient(colors: [position > 0 ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Metrics.fadeHeight)
                Rectangle()
                LinearGradient(colors: [.black, position < stopCount - 1 ? .clear : .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Metrics.fadeHeight)
            }
        }
    }

    /// A fact in the panel: its label in gray over its value, in full.
    struct FactView: View {
        let label: String
        let value: String

        var body: some View {
            VStack(alignment: .leading, spacing: Metrics.labelSpacing) {
                Text(label)
                    .foregroundStyle(.secondary)
                Text(value)
            }
            .font(.callout)
        }
    }
}

/// The full text of a tile or column on an item's page: the overview, or a column's facts.
struct MediaDetailPanel: Equatable {
    let title: String
    let subtitle: String?
    let text: String?
    let facts: [MediaDetailViewModel.Fact]
    /// What opened it, which focus goes back to.
    let opener: MediaDetailFocus

    /// The item's title, genres, tagline and overview.
    static func overview(_ page: MediaDetailViewModel) -> Self {
        MediaDetailPanel(
            title: page.item.name,
            subtitle: page.genres,
            text: [page.tagline, page.overview].compactMap { $0 }.joined(separator: "\n\n"),
            facts: [],
            opener: .overview
        )
    }

    static func column(_ column: MediaDetailViewModel.Column) -> Self {
        MediaDetailPanel(title: column.title, subtitle: nil, text: nil, facts: column.facts, opener: .column(column.id))
    }
}

extension MediaDetailPanelView {
    struct Metrics {
        static let width: CGFloat = 1000
        static let padding: CGFloat = 60
        static let spacing: CGFloat = 28
        static let subtitleSpacing: CGFloat = 6
        static let labelSpacing: CGFloat = 4
        static let cornerRadius: CGFloat = 40
        static let dimming = 0.5
        /// How far each Up, Down or swipe scrolls what's too long to fit: about five lines of `callout`.
        static let scrollStep: CGFloat = 200
        static var scroll: Animation { .smooth(duration: 0.3) }
        /// The edges' fade while there's more beyond them.
        static let fadeHeight: CGFloat = 60
        /// How far a panel as tall as it gets stays from the screen's top and bottom: the safe area's.
        static let screenMargin: CGFloat = 60
        /// The least a view can show and still take focus: too faint to see.
        static let faintest = 0.02
    }
}
