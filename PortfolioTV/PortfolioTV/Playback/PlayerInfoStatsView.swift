import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// The info panel's Stats tab: what's playing and how, on the Info tab's glass card, in four columns
/// (Stream, Video, Audio and Playback), each a header in the player's menus' header style over rows of
/// a label and its value, leaving out any whose value isn't known. AVKit has no tab like it, so it's
/// laid out as the Info tab is.
///
/// Each column is a button that takes focus as the item page's facts columns do, its platter lit with
/// focus (`ColumnButtonStyle`), but inset on the card by the same margin all round and between the
/// columns, its corners concentric with the card's (`ConcentricRectangle` in the card's
/// `containerShape`), so nothing of it reaches past the glass: Down from the tab lands on the first, and
/// Select opens it whole (`onOpen`), as the page opens a column, in the same panel. While focus is on a column, or one is open, the panel stays open
/// (`PlayerViewModel.holdInfo(_:)`, from `PlayerView`), so the stats stay up as the media plays.
///
/// Only the Playback column's rows (`LiveRows`) read how playback is keeping up, which changes about
/// once a second, so only they are drawn again as it does. The TV's mode is read only while the tab
/// shows (`DisplayModeObserver.observe()`, from its task). While the engine opens what's playing again,
/// the card keeps the last values, marked as updating.
struct PlayerInfoStatsView: View {
    let viewModel: PlayerInfoViewModel
    /// The TV's mode, which the player keeps, so a column opened over the panel reads it too.
    let display: DisplayModeObserver
    var focus: FocusState<PlayerView.Focus?>.Binding
    /// Select on a column, by its title.
    let onOpen: (String) -> Void

    var body: some View {
        let isUpdating = viewModel.isUpdatingStatistics
        let columns = viewModel.statsColumns
        HStack(alignment: .top, spacing: Metrics.inset) {
            ForEach(columns) { column in
                columnButton(column.title) {
                    RowsView(rows: column.rows)
                }
            }
            columnButton(viewModel.playbackColumnTitle) {
                LiveRows(viewModel: viewModel, display: display)
            }
        }
        // Every column's platter as tall as the tallest.
        .fixedSize(horizontal: false, vertical: true)
        .focusSection()
        // Down from the tabs lands on the first column.
        .defaultFocus(focus, .statsColumn(columns.first?.title ?? viewModel.playbackColumnTitle), priority: .userInitiated)
        .animation(Metrics.updatingFade) { $0.opacity(isUpdating ? Metrics.updatingOpacity : 1) }
        .padding(Metrics.inset)
        .frame(width: PlayerInfoPanelView.Metrics.width, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            if isUpdating {
                Text("Updating…")
                    .font(Metrics.headerFont)
                    .foregroundStyle(.white.opacity(Metrics.headerOpacity))
                    .padding(.top, Metrics.inset + Metrics.textTop)
                    .padding(.trailing, Metrics.inset + Metrics.textSide)
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: PlayerInfoDescriptionView.Metrics.cornerRadius))
        // What the columns' platters are concentric with.
        .containerShape(.rect(cornerRadius: PlayerInfoDescriptionView.Metrics.cornerRadius))
        .padding(.top, PlayerInfoDescriptionView.Metrics.top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await display.observe() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.info.statsCard")
    }

    /// A column as a button, lit with focus as the item page's facts columns are, that opens it whole.
    private func columnButton<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        Button { onOpen(title) } label: {
            ColumnView(title: title, rows: rows)
        }
        .buttonStyle(ColumnButtonStyle())
        .focused(focus, equals: .statsColumn(title))
        .accessibilityIdentifier("player.info.statsColumn")
        .accessibilityLabel(title)
    }
}

extension PlayerInfoStatsView {
    /// A column's focus, as the item page's facts columns show it (`MediaDetailPageView.FactsButtonStyle`:
    /// a platter of white at 10%, and the column a little larger), within the card: the platter fills the
    /// column, inset on the card, its corners concentric with the card's, and doesn't grow, so it never
    /// reaches past the glass; the column's text grows inside it.
    struct ColumnButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            Platter(configuration: configuration)
        }

        struct Platter: View {
            let configuration: Configuration
            @Environment(\.isFocused) private var isFocused

            var body: some View {
                configuration.label
                    .scaleEffect(isFocused ? Metrics.focusedTextScale : 1, anchor: .topLeading)
                    .padding(.horizontal, Metrics.textSide)
                    .padding(.vertical, Metrics.textTop)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(
                        .white.opacity(isFocused ? MediaDetailPageView.Metrics.tileOpacity : 0),
                        in: ConcentricRectangle(corners: .concentric(minimum: .fixed(Metrics.innerCornerRadius)))
                    )
                    .animation(MediaDetailPageView.Metrics.focusMotion, value: isFocused)
            }
        }
    }

    /// A column: its header, then its rows.
    struct ColumnView<Rows: View>: View {
        let title: String
        let rows: Rows

        init(title: String, @ViewBuilder rows: () -> Rows) {
            self.title = title
            self.rows = rows()
        }

        var body: some View {
            VStack(alignment: .leading, spacing: Metrics.headerSpacing) {
                Text(title)
                    .font(Metrics.headerFont)
                    .foregroundStyle(.white.opacity(Metrics.headerOpacity))
                rows
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// A column's rows, each its label, dimmed, and its value.
    struct RowsView: View {
        let rows: [PlayerInfoViewModel.StatsRow]

        var body: some View {
            Grid(alignment: .topLeading, horizontalSpacing: Metrics.labelSpacing, verticalSpacing: Metrics.rowSpacing) {
                ForEach(rows) { row in
                    GridRow {
                        Text(row.label)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                        Text(row.value)
                            .foregroundStyle(.white)
                            .lineLimit(Metrics.valueLineLimit)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("player.info.stat")
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(Metrics.rowFont)
        }
    }

    /// The Playback column's rows, which alone follow how playback is keeping up and the TV's mode.
    struct LiveRows: View {
        let viewModel: PlayerInfoViewModel
        let display: DisplayModeObserver

        var body: some View {
            RowsView(rows: viewModel.playbackRows(display: display.mode))
        }
    }

    struct Metrics {
        /// How far each column's platter is inset on the card, on every side and between columns: its
        /// outer corners are the card's 48, less this.
        static let inset: CGFloat = 12
        /// The least a platter's corner is, where it's nowhere near the card's.
        static let innerCornerRadius: CGFloat = 16
        /// From a platter's edges to its text: the text sits 32 points in from the card's sides and 26
        /// from its top, as before the columns took focus.
        static let textSide: CGFloat = 32 - inset
        static let textTop: CGFloat = 26 - inset
        /// How much a focused column's text grows, inside its platter, which doesn't.
        static let focusedTextScale: CGFloat = 1.03
        /// The player's menus' headers: `caption2`, white at half.
        static var headerFont: Font { .caption2 }
        static let headerOpacity = 0.5
        static let headerSpacing: CGFloat = 12
        static var rowFont: Font { .caption }
        static let labelSpacing: CGFloat = 14
        static let rowSpacing: CGFloat = 8
        static let valueLineLimit = 2
        /// The values dim a little while the engine opens what's playing again.
        static let updatingOpacity = 0.6
        static var updatingFade: Animation { .easeInOut(duration: 0.2) }
    }
}
