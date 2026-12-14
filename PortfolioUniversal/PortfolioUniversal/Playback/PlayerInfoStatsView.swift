import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// The info panel's Stats tab, as the TV's card: what's playing and how, in four columns (Stream, Video,
/// Audio and Playback), each a header over rows of a label and its value, leaving out any whose value
/// isn't known, scrolling where they don't fit. While the engine opens what's playing again, the last
/// values stay, dimmed, marked as updating.
///
/// Only the Playback column's rows (`LiveRows`) read how playback is keeping up, which changes about
/// once a second, so only they are drawn again as it does. There's no display mode to read here: tvOS's
/// `DisplayModeObserver` is the TV's alone.
struct PlayerInfoStatsView: View {
    let viewModel: PlayerInfoViewModel

    var body: some View {
        let isUpdating = viewModel.isUpdatingStatistics
        ScrollView([.horizontal, .vertical]) {
            VStack(alignment: .leading, spacing: Metrics.spacing) {
                if isUpdating {
                    Label("Updating…", systemImage: "arrow.triangle.2.circlepath")
                        .labelStyle(.titleAndIcon)
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: Metrics.columnSpacing) {
                    ForEach(viewModel.statsColumns) { column in
                        ColumnView(title: column.title) {
                            RowsView(rows: column.rows)
                        }
                    }
                    ColumnView(title: viewModel.playbackColumnTitle) {
                        LiveRows(viewModel: viewModel)
                    }
                }
                .opacity(isUpdating ? Metrics.updatingOpacity : 1)
            }
            .padding(Metrics.padding)
        }
        .scrollIndicators(.hidden)
        .animation(Metrics.updatingFade, value: isUpdating)
    }
}

extension PlayerInfoStatsView {
    /// A column: its header, as the menus' headers, over its rows.
    struct ColumnView<Rows: View>: View {
        let title: String
        @ViewBuilder let rows: Rows

        var body: some View {
            VStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                Text(title)
                    .font(.app(.caption).bold())
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Metrics.labelSpacing, verticalSpacing: Metrics.rowSpacing) {
                    rows
                }
            }
            .frame(minWidth: Metrics.columnMinWidth, alignment: .leading)
        }
    }

    /// A column's rows: each label, and its value beside it.
    struct RowsView: View {
        let rows: [PlayerInfoViewModel.StatsRow]

        var body: some View {
            ForEach(rows) { row in
                GridRow {
                    Text(row.label)
                        .foregroundStyle(.secondary)
                    Text(row.value)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.app(.caption))
            }
        }
    }

    /// The Playback column's rows, which follow playback about once a second.
    struct LiveRows: View {
        let viewModel: PlayerInfoViewModel

        var body: some View {
            RowsView(rows: viewModel.playbackRows(display: nil))
        }
    }

    struct Metrics {
        static let padding: CGFloat = 20
        static let spacing: CGFloat = 10
        static let columnSpacing: CGFloat = 28
        static let columnMinWidth: CGFloat = 180
        static let labelSpacing: CGFloat = 10
        static let rowSpacing: CGFloat = 5
        static let updatingOpacity = 0.5
        static var updatingFade: Animation { .easeInOut(duration: 0.25) }
    }
}
