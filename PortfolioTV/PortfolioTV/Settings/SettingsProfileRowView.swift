import PortfolioSharedUI
import SwiftUI

/// Someone drawn large atop a Settings menu, the open profile atop Profile & Accounts (the owner's ask:
/// "your profile picture with an edit overlay, profile name"): their picture, with an edit badge while
/// selecting it opens the pictures to choose. With focus, the picture lifts as a profile's on the profile
/// picker does, with no platter behind it. Their name is under it, typed in place (`SettingsNameRowView`),
/// or drawn here while it can't be changed (`showsName`).
struct SettingsProfileRowView: View {
    let row: SettingsMenu.Row
    let pictureURL: URL?
    let initials: String
    /// Whether their name is drawn under the picture, rather than in a row of its own.
    let showsName: Bool

    var body: some View {
        Button {
            row.select?()
        } label: {
            ProfileLabel(row: row, pictureURL: pictureURL, initials: initials, showsName: showsName)
        }
        .buttonStyle(LiftStyle())
        .listRowBackground(Color.clear)
        .accessibilityLabel(row.select == nil ? "\(row.title)’s Picture" : "Edit Picture")
        .accessibilityValue(row.title)
    }
}

extension SettingsProfileRowView {
    /// Draws the label as it is: the system's styles would put a platter around the round picture.
    struct LiftStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? Metrics.pressedScale : 1)
                .animation(Metrics.lift, value: configuration.isPressed)
        }
    }

    /// The picture, which lifts while the row has focus, with its badge.
    struct ProfileLabel: View {
        let row: SettingsMenu.Row
        let pictureURL: URL?
        let initials: String
        let showsName: Bool

        @Environment(\.isFocused) private var isFocused

        var body: some View {
            VStack(spacing: Metrics.spacing) {
                AvatarView(pictureURL: pictureURL, initials: initials)
                    .frame(width: Metrics.pictureSize, height: Metrics.pictureSize)
                    .overlay(alignment: .bottomTrailing) {
                        if row.select != nil {
                            Image(systemName: "pencil.circle.fill")
                                .font(.system(size: Metrics.badgeSize))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.black, .white)
                                .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.badgeShadowRadius)
                        }
                    }
                    .scaleEffect(isFocused ? Metrics.focusedScale : 1)
                    .shadow(color: .black.opacity(isFocused ? Metrics.shadowOpacity : 0), radius: Metrics.shadowRadius, y: Metrics.shadowOffset)
                if showsName {
                    Text(row.title)
                        .font(.title2.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .offset(y: isFocused ? Metrics.focusedTextOffset : 0)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Metrics.verticalPadding)
            .padding(.bottom, Metrics.bottomPadding)
            .animation(Metrics.lift, value: isFocused)
        }
    }

    /// All mine: a picture a little larger than the profile picker's at rest, lifting by a tenth, and its
    /// badge as the system's edit badges sit on a picture's corner.
    struct Metrics {
        static let pictureSize: CGFloat = 240
        static let focusedScale: CGFloat = 1.1
        static let pressedScale: CGFloat = 0.96
        static let badgeSize: CGFloat = 60
        static let badgeShadowRadius: CGFloat = 6
        static let spacing: CGFloat = 36
        /// How far the name moves down as the picture lifts, so they don't meet.
        static let focusedTextOffset: CGFloat = 12
        static let verticalPadding: CGFloat = 24
        /// Room for the picture's lift, above the name's row.
        static let bottomPadding: CGFloat = 16
        static let shadowOpacity: CGFloat = 0.35
        static let shadowRadius: CGFloat = 20
        static let shadowOffset: CGFloat = 12
        /// The profile picker's.
        static let lift = Animation.smooth(duration: 0.2)
    }
}
