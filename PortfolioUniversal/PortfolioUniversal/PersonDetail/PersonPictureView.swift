import PortfolioSharedUI
import SwiftUI

/// Someone's picture in a circle, filling the frame it's given, or their initials without one: in an
/// item's Cast & Crew, and at the top of their page.
struct PersonPictureView: View {
    let name: String
    let url: URL?
    var priority = ImagePriority.normal

    var body: some View {
        RemoteImageView(url: url, priority: priority) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            Circle()
                .fill(.fill.tertiary)
                .overlay {
                    Text(Self.initials(of: name))
                        .font(.app(.title2))
                        .foregroundStyle(.secondary)
                }
        }
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    /// "AA" for Amy Adams.
    static func initials(of name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }
}
