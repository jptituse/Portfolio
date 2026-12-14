import SwiftUI

/// What a fresh install opens on: adding the first server.
struct WelcomeView: View {
    let addServer: () -> Void
    #if DEBUG
    let continueWithSampleSession: () -> Void
    #endif

    var body: some View {
        VStack(spacing: Metrics.spacing) {
            PortfolioLogoView()
                .frame(width: Metrics.logoSize, height: Metrics.logoSize)
            VStack(spacing: Metrics.textSpacing) {
                Text("Welcome to Portfolio")
                    .font(.app(.largeTitle))
                    .bold()
                Text("Watch everything on your Jellyfin server.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            VStack(spacing: Metrics.buttonSpacing) {
                Button(action: addServer) {
                    Text("Add a Server")
                        .frame(minWidth: Metrics.buttonWidth)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.actions)
                .keyboardShortcut(.defaultAction)
                #if DEBUG
                // Temporary, so the signed-in app can be explored without a server.
                Button("Continue with a Sample Session (Debug)", action: continueWithSampleSession)
                    .buttonStyle(.borderless)
                #endif
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension WelcomeView {
    struct Metrics {
        static let spacing: CGFloat = 32
        static let textSpacing: CGFloat = 8
        static let buttonSpacing: CGFloat = 16
        static let logoSize: CGFloat = 128
        static let buttonWidth: CGFloat = 200
    }
}
