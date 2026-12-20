import PortfolioSharedUI
import SwiftUI

/// Signing an account in to Seerr, laid out as signing in to a server: the account, then Seerr's
/// address, a username and a password, on the leading half, and Seerr's icon and where it's connected on
/// the trailing half. Left empty, the username and password are the account's own, which their
/// placeholders name: it signs in with no password. Menu goes back out without signing in.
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
                VStack(spacing: Metrics.fieldSpacing) {
                    // The address in one field, a port after a colon, as the TV types Seerr's address.
                    TextField("Address", text: $viewModel.addressText, prompt: Text(verbatim: Metrics.addressPrompt))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("seerrSignIn.address")
                    TextField("Username", text: $viewModel.username, prompt: Text(viewModel.usernamePlaceholder))
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("seerrSignIn.username")
                    SecureField("Password", text: $viewModel.password, prompt: Text(viewModel.passwordPlaceholder))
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

    /// Seerr's icon, as its web app offers it for home screens, and where it's connected, once it is.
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
                Text("Seerr")
                    .font(.title2)
                    .bold()
                Text(viewModel.seerrDetails ?? viewModel.addressDescription)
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
        static let fieldSpacing: CGFloat = 16
        static let avatarSize: CGFloat = 180
        static let identitySpacing: CGFloat = 40
        static let identityPadding: CGFloat = 80
        static let logoHeight: CGFloat = 200
        static var addressPrompt: String { "192.168.1.10:\(SeerrAddressFields.defaultPort)" }
    }
}
