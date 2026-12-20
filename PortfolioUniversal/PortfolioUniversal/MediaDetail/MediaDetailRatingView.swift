import SwiftUI

/// The profile's own rating of an item among its page's actions: a star, filled once it's rated.
///
/// On iPhone and iPad its menu offers half a star to 5, the one given checked, and Clear Rating: the
/// TV's panel of stars is a menu there, as touch chooses from one at once. On a Mac it opens a slider
/// instead (`MediaDetailRatingSlider`; the owner's ask: "Rating buttons in the detail view are missing in
/// macOS and they should present a slider always not a menu to pick from in mac"), the star a button as
/// the other round actions are, which show there. Why the menu didn't show on a Mac wasn't found.
struct MediaDetailRatingView: View {
    let viewModel: MediaDetailRatingViewModel

    #if os(macOS)
    @State private var showsSlider = false

    var body: some View {
        Button {
            showsSlider = true
        } label: {
            Label(viewModel.title, systemImage: viewModel.symbol)
                .contentTransition(.symbolEffect(.replace))
        }
        .help(viewModel.title)
        .popover(isPresented: $showsSlider, arrowEdge: .bottom) {
            MediaDetailRatingSlider(viewModel: viewModel)
        }
    }
    #else
    var body: some View {
        MediaDetailRatingMenu(viewModel: viewModel)
            .menuIndicator(.hidden)
            .help(viewModel.title)
    }
    #endif
}

/// The profile's rating as a menu of half stars, with Clear Rating: the star's own on iPhone and iPad,
/// and on every platform the submenu the star folds into where the actions don't all fit
/// (`DetailActionsView`).
struct MediaDetailRatingMenu: View {
    let viewModel: MediaDetailRatingViewModel

    var body: some View {
        @Bindable var viewModel = viewModel
        Menu {
            Picker("Your Rating", selection: $viewModel.halves) {
                ForEach(MediaDetailRatingViewModel.options) { option in
                    Label(option.title, systemImage: option.symbol)
                        .tag(Optional(option.halves))
                }
            }
            .pickerStyle(.inline)
            Button("Clear Rating", systemImage: "star.slash", role: .destructive, action: viewModel.clear)
                .disabled(!viewModel.isRated)
        } label: {
            Label(viewModel.title, systemImage: viewModel.symbol)
                .contentTransition(.symbolEffect(.replace))
        }
    }
}

#if os(macOS)
/// A Mac's rating of an item, in a popover from its star: five stars showing the rating, a slider from
/// none to 5 in halves that rates the item as it moves, none at its start, and the rating in words.
struct MediaDetailRatingSlider: View {
    let viewModel: MediaDetailRatingViewModel

    var body: some View {
        @Bindable var viewModel = viewModel
        VStack(spacing: Metrics.spacing) {
            HStack(spacing: Metrics.starSpacing) {
                ForEach(Array(viewModel.starSymbols.enumerated()), id: \.offset) { _, symbol in
                    Image(systemName: symbol)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .font(.title2)
            .foregroundStyle(.yellow)
            .accessibilityHidden(true)
            Slider(value: $viewModel.stars, in: 0...Double(MediaDetailRatingViewModel.halvesInFive) / 2, step: 0.5) {
                Text("Your Rating")
            }
            .labelsHidden()
            .accessibilityValue(viewModel.ratingTitle)
            Text(viewModel.ratingTitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(Metrics.padding)
        .frame(width: Metrics.width)
    }

    /// Mine.
    struct Metrics {
        static let spacing: CGFloat = 10
        static let starSpacing: CGFloat = 4
        static let padding: CGFloat = 16
        static let width: CGFloat = 260
    }
}
#endif
