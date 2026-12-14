import SwiftUI

/// The profile's own rating of an item among its page's actions: a star, filled once it's rated, whose
/// menu offers half a star to 5, the one given checked, and Clear Rating. The TV's panel of stars is
/// a menu here, as touch and the pointer choose from one at once.
struct MediaDetailRatingView: View {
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
        .menuIndicator(.hidden)
        .help(viewModel.title)
    }
}
