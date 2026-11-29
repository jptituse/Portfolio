import PortfolioSharedUI
import SwiftUI

/// The info panel's Cast tab: everyone in the cast, in a row, each their picture in a circle with their
/// name and the character they play, as the TV app's InSight shows who's in a scene. The server knows
/// only the whole cast, not who's in each scene. The circles are the item page's Cast & Crew's.
struct PlayerInfoCastView: View {
    let viewModel: PlayerInfoViewModel
    var focus: FocusState<PlayerView.Focus?>.Binding

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if let cast = viewModel.cast, !cast.isEmpty {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Metrics.spacing) {
                        ForEach(cast) { person in
                            MediaDetailPersonView(
                                name: person.name,
                                role: person.role,
                                pictureURL: viewModel.pictureURL(of: person, pixelSize: CGSize(width: Metrics.pictureSize.width * displayScale, height: Metrics.pictureSize.height * displayScale))
                            )
                            .focused(focus, equals: .person(person.id))
                        }
                    }
                    .padding(.top, Metrics.top)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .focusSection()
                // Down from the tabs lands on the first.
                .defaultFocus(focus, cast.first.map { .person($0.id) }, priority: .userInitiated)
            } else if viewModel.cast != nil {
                Text("No cast is listed for this.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, Metrics.messageTop)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension PlayerInfoCastView {
    struct Metrics {
        static let pictureSize = MediaDetailPageView.Metrics.pictureSize
        static let spacing = MediaDetailPageView.Metrics.itemSpacing
        /// Room above the circles for one to grow with focus, under the tabs.
        static let top: CGFloat = 34
        static let messageTop: CGFloat = 14
    }
}
