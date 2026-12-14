import PortfolioSharedUI
import SwiftUI

/// The info panel's Cast tab, as the TV's: everyone in the cast in a row, each their picture in a circle,
/// their name, and the character they play, as the TV app's InSight shows who's in a scene. The server
/// knows only the whole cast, not who's in each scene.
struct PlayerInfoCastView: View {
    let viewModel: PlayerInfoViewModel

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let cast = viewModel.cast {
            if cast.isEmpty {
                Text("No cast is listed for this.")
                    .foregroundStyle(.secondary)
                    .padding(Metrics.padding)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: Metrics.spacing) {
                        ForEach(cast) { person in
                            VStack(spacing: Metrics.lineSpacing) {
                                picture(of: person)
                                Text(person.name)
                                    .font(.app(.subheadline).weight(.semibold))
                                    .lineLimit(2)
                                if let role = person.role {
                                    Text(role)
                                        .font(.app(.caption))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .multilineTextAlignment(.center)
                            .frame(width: Metrics.width)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(Metrics.padding)
                }
                .scrollIndicators(.hidden)
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(Metrics.padding)
        }
    }

    private func picture(of person: PlayerInfoViewModel.Person) -> some View {
        let pixels = CGSize(width: Metrics.pictureSize * displayScale, height: Metrics.pictureSize * displayScale)
        return RemoteImageView(url: viewModel.pictureURL(of: person, pixelSize: pixels)) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .foregroundStyle(.secondary)
        }
        .frame(width: Metrics.pictureSize, height: Metrics.pictureSize)
        .clipShape(.circle)
    }
}

extension PlayerInfoCastView {
    struct Metrics {
        static let pictureSize: CGFloat = 76
        static let width: CGFloat = 104
        static let spacing: CGFloat = 16
        static let lineSpacing: CGFloat = 4
        static let padding: CGFloat = 20
    }
}
