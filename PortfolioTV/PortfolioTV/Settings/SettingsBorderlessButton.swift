import PortfolioSharedUI
import SwiftUI

/// A Settings row drawn as a borderless button rather than a row: Switch Profile under the profile's name,
/// and Add Server at the end of the Servers header (the owner's ask: "a trailing aligned button in the
/// header section that's borderless"). At rest it's its symbol and title alone, with no platter; with
/// focus, a white capsule lifts behind it, as the info panel's tabs and the skip button do.
struct SettingsBorderlessButton: View {
    let row: SettingsMenu.Row
    let systemImage: String?
    let font: Font

    var body: some View {
        Button {
            row.select?()
        } label: {
            if let systemImage {
                Label(row.title, systemImage: systemImage)
            } else {
                Text(row.title)
            }
        }
        .buttonStyle(Style(font: font))
        .disabled(row.select == nil)
        .listRowBackground(Color.clear)
    }
}

extension SettingsBorderlessButton {
    struct Style: ButtonStyle {
        let font: Font

        func makeBody(configuration: Configuration) -> some View {
            Lifted(configuration: configuration, font: font)
        }
    }

    private struct Lifted: View {
        let configuration: ButtonStyleConfiguration
        let font: Font

        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .font(font)
                .lineLimit(1)
                .foregroundStyle(isFocused ? Color.black : Color.secondary)
                .padding(.horizontal, Metrics.horizontalPadding)
                .padding(.vertical, Metrics.verticalPadding)
                .background {
                    Capsule()
                        .fill(Color.white)
                        .opacity(isFocused ? 1 : 0)
                        .shadow(color: .black.opacity(isFocused ? Metrics.shadowOpacity : 0), radius: Metrics.shadowRadius, y: Metrics.shadowOffset)
                }
                .scaleEffect(configuration.isPressed ? Metrics.pressedScale : isFocused ? Metrics.focusedScale : 1)
                .animation(Metrics.lift, value: isFocused)
                .animation(Metrics.lift, value: configuration.isPressed)
        }
    }

    /// All mine.
    struct Metrics {
        static let horizontalPadding: CGFloat = 24
        static let verticalPadding: CGFloat = 10
        static let focusedScale: CGFloat = 1.08
        static let pressedScale: CGFloat = 0.96
        static let shadowOpacity: CGFloat = 0.3
        static let shadowRadius: CGFloat = 12
        static let shadowOffset: CGFloat = 6
        static let lift = Animation.smooth(duration: 0.2)
    }
}
