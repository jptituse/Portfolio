import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A show's seasons and episodes, on its page or an episode's: a season picker, segmented while the
/// seasons fit across, else a menu, over a row of every episode scrolled by hand, season after season,
/// starting where the user is in the show (`MediaDetailEpisodesViewModel`). An episode's still plays it,
/// and its words open its page.
struct MediaDetailEpisodesView: View {
    @State private var viewModel: MediaDetailEpisodesViewModel

    @Environment(\.openPage) private var openPage

    init(page: MediaDetailViewModel) {
        _viewModel = State(initialValue: MediaDetailEpisodesViewModel(page: page))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.pickerSpacing) {
            seasonPicker
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Metrics.spacing) {
                    ForEach(viewModel.episodes, id: \.item.id) { card in
                        MediaDetailEpisodeView(card: card) {
                            openPage(viewModel.page.pageCard(for: card))
                        }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, ShelfView.Metrics.liftRoom)
            }
            .contentMargins(.horizontal, ShelfView.Metrics.margin, for: .scrollContent)
            .scrollPosition(id: $viewModel.scrolledEpisode, anchor: .leading)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onScrollPhaseChange { _, phase in
                viewModel.scrolling(byHand: phase == .interacting || phase == .decelerating)
            }
        }
        // Where the user is in the show, as soon as the episodes are in.
        .onChange(of: viewModel.page.startingEpisodeID, initial: true) {
            viewModel.start()
        }
    }

    @ViewBuilder private var seasonPicker: some View {
        let seasons = viewModel.seasons
        if seasons.count > 1, let selected = viewModel.selectedSeason {
            let selection = Binding {
                selected
            } set: { season in
                withAnimation(Metrics.scroll) { viewModel.choose(season) }
            }
            ViewThatFits(in: .horizontal) {
                GlassSegmentedPicker("Season", selection: selection, choices: seasons.map(\.id)) { id in
                    seasons.first { $0.id == id }?.name ?? ""
                }
                .fixedSize()
                picker(seasons, selection: selection)
                    .pickerStyle(.menu)
                    .fixedSize()
            }
            .labelsHidden()
            .padding(.horizontal, ShelfView.Metrics.margin)
        } else {
            SectionTitleView(title: seasons.first?.name ?? String(localized: "Episodes"))
        }
    }

    private func picker(_ seasons: [MediaDetailViewModel.Season], selection: Binding<Int>) -> some View {
        Picker("Season", selection: selection) {
            ForEach(seasons) { season in
                Text(season.name).tag(season.id)
            }
        }
    }
}

extension MediaDetailEpisodesView {
    struct Metrics {
        static let pickerSpacing: CGFloat = 8
        static let spacing: CGFloat = 16
        static var scroll: Animation { .smooth(duration: 0.35) }
    }
}
