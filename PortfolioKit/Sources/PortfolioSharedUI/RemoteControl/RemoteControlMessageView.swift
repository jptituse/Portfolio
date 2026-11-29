import SwiftUI

/// A message another app or the server's dashboard sent (`RemoteControlViewModel.message`), over
/// whatever's on screen while it shows. There's no system toast to show it in, so it's drawn as the
/// system's own notices are: a small platter of the system's regular material in the top trailing
/// corner, within the safe area, its header in bold over its text, sliding down into place and back up
/// as it goes. It takes no focus and no presses, so nothing under it changes.
public struct RemoteControlMessageView: View {
    let viewModel: RemoteControlViewModel

    public init(viewModel: RemoteControlViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ZStack(alignment: .topTrailing) {
            if let message = viewModel.message {
                VStack(alignment: .leading, spacing: Metrics.lineSpacing) {
                    if let header = message.header {
                        Text(header)
                            .font(.headline)
                    }
                    Text(message.text)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(Metrics.lineLimit)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: Metrics.width, alignment: .leading)
                .padding(Metrics.padding)
                .background(.regularMaterial, in: .rect(cornerRadius: Metrics.cornerRadius))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("remoteControl.message")
                .id(message.id)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .animation(Metrics.motion, value: viewModel.message)
        .allowsHitTesting(false)
    }
}

extension RemoteControlMessageView {
    struct Metrics {
        /// A third of a TV's width at most: small, as the system's notices are.
        static let width: CGFloat = 600
        static let padding: CGFloat = 32
        static let cornerRadius: CGFloat = 32
        static let lineSpacing: CGFloat = 6
        /// Enough for a few sentences; anything longer is cut short.
        static let lineLimit = 6
        static let motion = Animation.smooth(duration: 0.4)
    }
}
