import PortfolioSharedUI
import SwiftUI

/// Signing in to Seerr with a password, laid out as signing in to a server: who's signing in and their
/// password on the leading half, Seerr's icon and address on the trailing half. An account picked from
/// the server only types its password; another account types its username or email address too.
struct SeerrSignInView: View {
    @Bindable var viewModel: SeerrSignInViewModel

    var body: some View {
        OnboardingSplitView {
            VStack(spacing: Metrics.spacing) {
                if let tile = viewModel.tile {
                    AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                        .frame(width: Metrics.avatarSize, height: Metrics.avatarSize)
                }
                VStack(spacing: Metrics.headerSpacing) {
                    Text(viewModel.title)
                        .font(.title)
                        .bold()
                    Text(viewModel.prompt)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                if viewModel.asksForUsername {
                    TextField(viewModel.usernamePrompt, text: $viewModel.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("seerrSignIn.username")
                }
                if viewModel.asksForPassword {
                    SecureField("Password", text: $viewModel.password)
                        .textContentType(.password)
                        .onSubmit(signIn)
                        .accessibilityIdentifier("seerrSignIn.password")
                }
                Button(action: signIn) {
                    if viewModel.isSigningIn {
                        ProgressView()
                    } else {
                        Text("Sign In")
                    }
                }
                .disabled(!viewModel.canSignIn)
                .accessibilityIdentifier("seerrSignIn.signIn")
                if let errorMessage = viewModel.errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("seerrSignIn.error")
                }
            }
        } trailing: {
            seerrIdentity
        }
    }

    /// Seerr's icon, as its web app offers it for home screens, and where it is.
    private var seerrIdentity: some View {
        VStack(spacing: Metrics.identitySpacing) {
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
            .frame(height: Metrics.logoHeight)
            VStack(spacing: Metrics.headerSpacing) {
                Text(viewModel.seerrName)
                    .font(.title2)
                    .bold()
                Text(viewModel.seerrDetails)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Metrics.identityPadding)
        }
    }

    private func signIn() {
        Task { await viewModel.signIn() }
    }
}

extension SeerrSignInView {
    /// As `SignInView`'s, so the two read as one way of signing in.
    struct Metrics {
        static let spacing: CGFloat = 32
        static let headerSpacing: CGFloat = 12
        static let avatarSize: CGFloat = 180
        static let identitySpacing: CGFloat = 40
        static let identityPadding: CGFloat = 80
        static let logoHeight: CGFloat = 200
    }
}
