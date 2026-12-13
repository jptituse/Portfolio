import PortfolioSharedUI
import SwiftUI

/// The info panel's Info tab, as the system player's (`AVUnifiedPlayerInfoPanelDescriptionView`): on a
/// glass panel, the item's artwork, then its heading, what happens in it (three lines, fading out
/// before a bold MORE if there's more, which Select shows whole) and its genre, year, length, rating and
/// format, and on the right its action, Start Over. Down from the tabs lands on the action; Left from
/// it reaches the overview. The Up Next tab describes the next episode the same way, with its still,
/// and Play.
struct PlayerInfoDescriptionView: View {
    let description: PlayerInfoViewModel.Description
    /// Where its artwork is, covering a size in pixels.
    let artworkURL: (CGSize) -> URL?
    /// Whether its artwork is blurred, for Spoiler Protection.
    var blursArtwork = false
    let action: Action
    var focus: FocusState<PlayerView.Focus?>.Binding
    /// Select on the overview, to read all of it.
    let onShowOverview: (String) -> Void

    @Environment(\.displayScale) private var displayScale
    /// Whether the overview runs past its three lines.
    @State private var isTruncated = false

    var body: some View {
        let artworkWidth = Metrics.artworkHeight * description.artworkAspectRatio
        ZStack(alignment: .topLeading) {
            HStack(alignment: .center, spacing: Metrics.artworkSpacing) {
                artwork(width: artworkWidth)
                text
                    .frame(width: Metrics.contentWidth - artworkWidth - Metrics.artworkSpacing, alignment: .leading)
            }
            .frame(height: Metrics.artworkHeight)
            .padding(Metrics.inset)
            actions
                .frame(width: Metrics.actionsWidth)
                .frame(maxHeight: .infinity)
                .padding(.leading, Metrics.actionsLeading)
        }
        .frame(width: PlayerInfoPanelView.Metrics.width, height: Metrics.height, alignment: .topLeading)
        .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cornerRadius))
        .padding(.top, Metrics.top)
        .focusSection()
        // Down from the tabs lands on the action, not the overview nearer it.
        .defaultFocus(focus, .infoAction(action.id), priority: .userInitiated)
    }

    private func artwork(width: CGFloat) -> some View {
        RemoteImageView(url: artworkURL(CGSize(width: width * displayScale, height: Metrics.artworkHeight * displayScale))) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: blursArtwork ? MediaCardView.Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
        }
        .frame(width: width, height: Metrics.artworkHeight)
        .clipShape(.rect(cornerRadius: Metrics.artworkCornerRadius))
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(description.heading)
                .font(Metrics.headingFont)
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(height: Metrics.headingHeight, alignment: .top)
            if let overview = description.overview {
                overviewButton(overview)
                    .padding(.bottom, Metrics.metadataSpacing)
            }
            metadata
        }
    }

    /// The overview, three lines at most, which takes focus (once focus is in the tab, or on all of it,
    /// which gives focus back to it: from the tabs, Down goes to the actions) and shows all of it on
    /// Select.
    private func overviewButton(_ overview: String) -> some View {
        let focused = focus.wrappedValue
        let isInTab = [.overview, .overviewText, .infoAction(action.id)].contains(focused)
        return Button {
            onShowOverview(overview)
        } label: {
            OverviewText(text: overview, isTruncated: isTruncated)
                .background {
                    // As it would lay out with no limit, to know whether it runs past three lines.
                    Text(overview)
                        .font(Metrics.overviewFont)
                        .lineSpacing(Metrics.overviewLineSpacing)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .onGeometryChange(for: Bool.self, of: { $0.size.height > Metrics.overviewHeight + 1 }) { isTruncated = $0 }
                        .frame(height: Metrics.overviewHeight, alignment: .top)
                        .clipped()
                }
        }
        .buttonStyle(OverviewButtonStyle())
        .disabled(!isInTab)
        .focused(focus, equals: .overview)
        .accessibilityLabel(overview)
        .accessibilityIdentifier("player.info.overview")
    }

    private var metadata: some View {
        HStack(alignment: .center, spacing: Metrics.badgeGroupSpacing) {
            if let metadata = description.metadata {
                Text(metadata)
                    .font(Metrics.metadataFont)
                    .foregroundStyle(.white)
            }
            HStack(spacing: Metrics.badgeSpacing) {
                if let rating = description.contentRating {
                    MediaDetailInfoView.BadgeView(label: rating)
                }
                ForEach(description.badges, id: \.self) { badge in
                    MediaDetailInfoView.BadgeView(label: badge, isSmall: true)
                }
            }
            .foregroundStyle(.white)
        }
        .lineLimit(1)
        .frame(height: Metrics.metadataHeight)
    }

    private var actions: some View {
        VStack(spacing: Metrics.actionSpacing) {
            Button(action: action.perform) {
                Label {
                    Text(action.title)
                } icon: {
                    // As large as the system's, beside the name.
                    Image(systemName: action.systemImage)
                        .imageScale(.large)
                }
                .frame(maxWidth: .infinity)
            }
            .focused(focus, equals: .infoAction(action.id))
            .accessibilityIdentifier(action.accessibilityIdentifier)
            // FIXME: Add to Watchlist, as the system player's second action, once the plus saves (#39).
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .font(Metrics.actionFont)
    }
}

extension PlayerInfoDescriptionView {
    /// The action on the card's right, such as Start Over.
    struct Action {
        let id: PlayerView.InfoAction
        let title: LocalizedStringResource
        let systemImage: String
        let accessibilityIdentifier: String
        let perform: () -> Void

        /// The Info tab's: plays what's playing from its beginning.
        static func startOver(_ perform: @escaping () -> Void) -> Action {
            Action(id: .startOver, title: "Start Over", systemImage: "arrow.counterclockwise", accessibilityIdentifier: "player.info.startOver", perform: perform)
        }

        /// The Up Next tab's: plays the next episode now.
        static func playNext(_ perform: @escaping () -> Void) -> Action {
            Action(id: .playNext, title: "Play", systemImage: "play.fill", accessibilityIdentifier: "player.info.playNext", perform: perform)
        }
    }

    /// The overview cut off after three lines, as `AVTrailingFadeTextView` does: if there's more, the
    /// last line fades out before a bold MORE at its end.
    struct OverviewText: View {
        let text: String
        let isTruncated: Bool

        var body: some View {
            Text(text)
                .font(Metrics.overviewFont)
                .lineSpacing(Metrics.overviewLineSpacing)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, maxHeight: Metrics.overviewHeight, alignment: .topLeading)
                .clipped()
                .mask {
                    if isTruncated {
                        VStack(spacing: 0) {
                            Rectangle()
                            HStack(spacing: 0) {
                                Rectangle()
                                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                    .frame(width: Metrics.fadeWidth)
                                Color.clear
                                    .frame(width: Metrics.moreReserve)
                            }
                            .frame(height: Metrics.overviewLineHeight)
                        }
                    } else {
                        Rectangle()
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isTruncated {
                        Text("MORE")
                            .font(Metrics.moreFont)
                            .foregroundStyle(.white)
                            .padding(.trailing, Metrics.moreTrailing)
                            .padding(.bottom, Metrics.moreBottom)
                    }
                }
        }
    }

    /// The overview's platter, white at 20% with focus, reaching a little past its text, as the
    /// system's floating content does.
    struct OverviewButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            OverviewPlatter(label: configuration.label)
        }
    }

    struct OverviewPlatter<Label: View>: View {
        let label: Label
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            label
                .background {
                    RoundedRectangle(cornerRadius: Metrics.platterCornerRadius)
                        .fill(.white.opacity(Metrics.platterOpacity))
                        .padding(.horizontal, -Metrics.platterHorizontalOverhang)
                        .padding(.vertical, -Metrics.platterVerticalOverhang)
                        .opacity(isFocused ? 1 : 0)
                }
                .animation(PlayerInfoPanelView.Metrics.focusMotion, value: isFocused)
        }
    }

    /// Measured from tvOS 27.2's AVKit player in the simulator, at 1080p points.
    struct Metrics {
        /// The glass panel, in from the top of the panel's content.
        static let top: CGFloat = 14
        static let height: CGFloat = 250
        static let cornerRadius: CGFloat = 48
        static let inset: CGFloat = 23
        static let artworkHeight: CGFloat = 204
        static let artworkCornerRadius: CGFloat = 25
        static let artworkSpacing: CGFloat = 40
        /// The artwork and the text together: a 2:3 poster leaves the text 1050 points.
        static let contentWidth: CGFloat = 1226
        static var headingFont: Font { .callout.bold() }
        /// From the heading's top to the overview's.
        static let headingHeight: CGFloat = 47
        static var overviewFont: Font { .caption }
        /// Three lines of it, 32 points apart.
        static let overviewLineHeight: CGFloat = 32
        static let overviewHeight: CGFloat = 96
        static let overviewLineSpacing: CGFloat = 2
        static let fadeWidth: CGFloat = 50
        /// The room MORE takes at the end of the last line.
        static let moreReserve: CGFloat = 80
        static var moreFont: Font { .caption.bold() }
        static let moreTrailing: CGFloat = 5
        static let moreBottom: CGFloat = 2
        static let platterOpacity = 0.2
        static let platterCornerRadius: CGFloat = 12
        static let platterHorizontalOverhang: CGFloat = 12
        static let platterVerticalOverhang: CGFloat = 7.5
        /// From the overview's bottom to the metadata's top.
        static let metadataSpacing: CGFloat = 13
        static var metadataFont: Font { .caption }
        static let metadataHeight: CGFloat = 30
        static let badgeGroupSpacing: CGFloat = 15
        static let badgeSpacing: CGFloat = 12
        /// The actions, 1350 points in from the glass's leading edge, centered on it vertically.
        static let actionsLeading: CGFloat = 1350
        static let actionsWidth: CGFloat = 360
        static let actionSpacing: CGFloat = 16
        static var actionFont: Font { .body }
    }
}
