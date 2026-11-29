import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// A column of the info panel's Stats, opened whole over the player, in the panel the item page opens
/// its facts columns in (`MediaDetailPanelView.Frame`): its header, then every row, each value in full.
/// Playback's rows keep following how playback is keeping up, read by their own small view, and the TV's
/// mode is read while it shows. Select or Menu closes it.
struct PlayerInfoStatsColumnView: View {
    let viewModel: PlayerInfoViewModel
    let display: DisplayModeObserver
    /// The column's title.
    let title: String
    let onClose: () -> Void

    var body: some View {
        MediaDetailPanelView.Frame(title: title, onClose: onClose) {
            if title == viewModel.playbackColumnTitle {
                LiveFacts(viewModel: viewModel, display: display)
            } else {
                Facts(rows: viewModel.statsColumns.first { $0.title == title }?.rows ?? [])
            }
        }
        .task { await display.observe() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.info.statsPopover")
    }
}

extension PlayerInfoStatsColumnView {
    /// Each row, its label in gray over its value.
    struct Facts: View {
        let rows: [PlayerInfoViewModel.StatsRow]

        var body: some View {
            ForEach(rows) { row in
                MediaDetailPanelView.FactView(label: row.label, value: row.value)
            }
        }
    }

    /// Playback's rows, which alone follow how playback is keeping up and the TV's mode.
    struct LiveFacts: View {
        let viewModel: PlayerInfoViewModel
        let display: DisplayModeObserver

        var body: some View {
            Facts(rows: viewModel.playbackRows(display: display.mode))
        }
    }
}
