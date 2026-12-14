import PortfolioSharedUI
import SwiftUI

/// Signing in to Seerr with a password, laid out as signing in to a server: who's signing in, or Seerr's
/// icon for another account, then their password, and which Seerr it is beneath. It's always in a sheet,
/// too narrow for the TV's two halves, so it's one column (mine). An account picked from the server only
/// types its password; another account types its username or email address too.
struct SeerrSignInView: View {
    @Bindable var viewModel: SeerrSignInViewModel

    var body: some View {
        OnboardingFormView {
            VStack(spacing: Metrics.headerSpacing) {
                if let tile = viewModel.tile {
                    AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                        .frame(width: Metrics.avatarSize, height: Metrics.avatarSize)
                        .clipShape(.circle)
                } else {
                    seerrIcon
                        .frame(height: Metrics.iconHeight)
                }
                Text(viewModel.title)
                    .font(.app(.largeTitle))
                    .bold()
                Text(viewModel.prompt)
                    .foregroundStyle(.secondary)
            }
        } content: {
            if viewModel.asksForUsername {
                TextField(viewModel.usernamePrompt, text: $viewModel.username)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    #endif
                    .onSubmit(signIn)
                    .accessibilityIdentifier("seerrSignIn.username")
            }
            if viewModel.asksForPassword {
                SecureField("Password", text: $viewModel.password)
                    .textContentType(.password)
                    .onSubmit(signIn)
                    .accessibilityIdentifier("seerrSignIn.password")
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
            .accessibilityIdentifier("seerrSignIn.signIn")
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("seerrSignIn.error")
            }
            seerrIdentity
        }
        .toolbarTitleDisplayMode(.inline)
    }

    /// Which Seerr it signs in to, small, under the fields.
    private var seerrIdentity: some View {
        Label {
            Text(viewModel.seerrDetails)
        } icon: {
            seerrIcon
                .frame(width: Metrics.smallIconSize, height: Metrics.smallIconSize)
        }
        .font(.app(.footnote))
        .foregroundStyle(.secondary)
        .padding(.top, Metrics.identityPadding)
    }

    /// Seerr's icon, as its web app offers it for home screens.
    private var seerrIcon: some View {
        RemoteImageView(url: viewModel.seerrIconURL) { image in
            image
                .resizable()
                .scaledToFit()
        } placeholder: {
            Image(systemName: "film.stack")
                .resizable()
                .scaledToFit()
                .fontWeight(.light)
        }
    }

    private func signIn() {
        guard viewModel.canSignIn else { return }
        Task { await viewModel.signIn() }
    }
}

extension SeerrSignInView {
    /// As `SignInView`'s, so the two read as one way of signing in.
    struct Metrics {
        static let headerSpacing: CGFloat = 8
        static let avatarSize: CGFloat = 96
        static let iconHeight: CGFloat = 72
        static let smallIconSize: CGFloat = 18
        static let identityPadding: CGFloat = 8
    }
}
