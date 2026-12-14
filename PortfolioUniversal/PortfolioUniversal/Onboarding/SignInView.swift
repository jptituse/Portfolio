import PortfolioSharedUI
import SwiftUI

/// Signing in as someone, beside the server's branding: its icon and name, and its splash image and
/// login message if it has them, as on the TV. In a narrow window the branding sits above the fields.
struct SignInView: View {
    @Bindable var viewModel: SignInViewModel

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isCompact: Bool { horizontalSizeClass == .compact }
    #else
    private let isCompact = false
    #endif

    var body: some View {
        Group {
            if isCompact {
                fields
            } else {
                HStack(spacing: 0) {
                    fields
                        .frame(maxWidth: .infinity)
                    branding
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .ignoresSafeArea()
                }
            }
        }
        .toolbarTitleDisplayMode(.inline)
        .task { await viewModel.loadBranding() }
    }

    private var fields: some View {
        OnboardingFormView {
            VStack(spacing: Metrics.headerSpacing) {
                if let tile = viewModel.tile {
                    AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                        .frame(width: Metrics.avatarSize, height: Metrics.avatarSize)
                        .clipShape(.circle)
                } else if isCompact {
                    serverIcon
                        .frame(height: Metrics.compactIconHeight)
                }
                Text(viewModel.title)
                    .font(.app(.largeTitle))
                    .bold()
                Text(viewModel.prompt)
                    .foregroundStyle(.secondary)
            }
        } content: {
            if viewModel.asksForUsername {
                TextField("Username", text: $viewModel.username)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .onSubmit(signIn)
            }
            if viewModel.asksForPassword {
                SecureField("Password", text: $viewModel.password)
                    .textContentType(.password)
                    .onSubmit(signIn)
            }
            Button(action: signIn) {
                Group {
                    if viewModel.isSigningIn {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Sign In")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.actions)
            .keyboardShortcut(.defaultAction)
            .disabled(!viewModel.canSignIn)
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
            if let loginMessage = viewModel.loginMessage {
                Text(loginMessage)
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var branding: some View {
        VStack(spacing: Metrics.identitySpacing) {
            serverIcon
                .frame(height: Metrics.iconHeight)
            VStack(spacing: Metrics.headerSpacing) {
                Text(viewModel.serverName)
                    .font(.app(.title))
                    .bold()
                Text(viewModel.serverDetails)
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if let splashImageURL = viewModel.splashImageURL {
                RemoteImageView(url: splashImageURL) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .blur(radius: Metrics.splashBlur, opaque: true)
                        .overlay(.black.opacity(Metrics.splashDimming))
                } placeholder: {
                    Color.clear
                }
            } else {
                Rectangle().fill(.fill.quaternary)
            }
        }
    }

    @ViewBuilder private var serverIcon: some View {
        if let serverIconURL = viewModel.serverIconURL {
            RemoteImageView(url: serverIconURL) { image in
                image
                    .resizable()
                    .scaledToFit()
            } placeholder: {
                serverIconStandIn
            }
        } else {
            serverIconStandIn
        }
    }

    private var serverIconStandIn: some View {
        Image(systemName: "server.rack")
            .resizable()
            .scaledToFit()
            .fontWeight(.light)
    }

    private func signIn() {
        guard viewModel.canSignIn else { return }
        Task { await viewModel.signIn() }
    }
}

extension SignInView {
    struct Metrics {
        static let headerSpacing: CGFloat = 8
        static let identitySpacing: CGFloat = 24
        static let avatarSize: CGFloat = 96
        static let iconHeight: CGFloat = 96
        static let compactIconHeight: CGFloat = 56
        static let splashBlur: CGFloat = 30
        static let splashDimming = 0.45
    }
}
