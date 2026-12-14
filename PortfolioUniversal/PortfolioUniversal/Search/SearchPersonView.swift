import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Someone Search found: their picture in a circle over their name, as an item's Cast & Crew draws them.
/// Clicking or tapping them opens their page.
struct SearchPersonView: View {
    let person: Person
    let pictureURL: URL?
    let diameter: CGFloat

    @Environment(\.openPage) private var openPage

    var body: some View {
        Button {
            openPage(person)
        } label: {
            VStack(spacing: Metrics.nameSpacing) {
                RemoteImageView(url: pictureURL) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    ImagePlaceholderView()
                        .overlay {
                            Image(systemName: "person.fill")
                                .font(.system(size: diameter * Metrics.symbolShare))
                                .foregroundStyle(.secondary)
                        }
                }
                .frame(width: diameter, height: diameter)
                .clipShape(.circle)
                .pointerLift(in: .circle)
                Text(person.name)
                    .font(.app(.caption))
                    .lineLimit(Metrics.nameLines, reservesSpace: true)
                    .multilineTextAlignment(.center)
                    .frame(width: diameter)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(person.name)
        .accessibilityIdentifier("search.person")
    }
}

extension SearchPersonView {
    struct Metrics {
        static let nameSpacing: CGFloat = 8
        static let nameLines = 2
        static let symbolShare: CGFloat = 0.35
    }
}
