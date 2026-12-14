import PortfolioSharedUI
import SwiftUI

/// One of Settings' icons, at a size: a top-level menu's symbol white on a rounded square of its color,
/// as the system's Settings draws its own; a server's or Seerr's icon, rounded; someone's picture, in a
/// circle; or Portfolio's own icon.
struct SettingsIconView: View {
    let icon: SettingsIcon
    let size: CGFloat

    var body: some View {
        content
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch icon {
        case .symbol(let symbol):
            RoundedRectangle(cornerRadius: size * Metrics.cornerRatio, style: .continuous)
                .fill(Metrics.color(of: symbol).gradient)
                .overlay {
                    // Fitted into the middle of the platter, whatever the symbol's shape, as the system's
                    // Settings draws its own: sized by a font, a wide symbol such as two people ran to the
                    // platter's edges.
                    Image(systemName: symbol)
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.medium)
                        .foregroundStyle(.white)
                        .frame(width: size * Metrics.symbolShare, height: size * Metrics.symbolShare)
                }
        case .glyph(let symbol):
            glyph(symbol)
        case .image(let url, let placeholder):
            RemoteImageView(url: url) { image in
                image
                    .resizable()
                    .scaledToFit()
            } placeholder: {
                glyph(placeholder)
            }
            .clipShape(.rect(cornerRadius: size * Metrics.cornerRatio, style: .continuous))
        case .person(let url, let placeholder):
            RemoteImageView(url: url) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                glyph(placeholder)
            }
            .clipShape(.circle)
        case .profilePicture(let picture):
            ProfilePictureView(picture: picture)
                .clipShape(.circle)
        case .portfolio:
            Image(.portfolioIcon)
                .resizable()
                .scaledToFit()
                .clipShape(.rect(cornerRadius: size * Metrics.cornerRatio, style: .continuous))
        }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .fontWeight(.light)
            .foregroundStyle(.secondary)
    }
}

extension SettingsIconView {
    struct Metrics {
        /// As the system rounds an app's icon.
        static let cornerRatio: CGFloat = 0.225
        /// The square in the platter's middle its symbol fits, of its side (mine, close to the system's
        /// Settings).
        static let symbolShare: CGFloat = 0.6
        #if os(macOS)
        /// Beside a row and in the sidebar, as System Settings draws its own.
        static let rowSize: CGFloat = 22
        #else
        /// Beside a row, as the Settings app draws its own.
        static let rowSize: CGFloat = 29
        #endif
        /// Atop a menu's page.
        static let headerSize: CGFloat = 64

        /// Each top-level menu's color, close to the system's Settings for its kind (mine).
        static func color(of symbol: String) -> Color {
            switch symbol {
            case "paintbrush": .blue
            case "tv": .indigo
            case "hifispeaker.2": .pink
            case "play.rectangle": .red
            case "server.rack": .teal
            case "person.2": .orange
            case "puzzlepiece.extension": .purple
            case "film.stack": .purple
            default: .gray
            }
        }
    }
}
