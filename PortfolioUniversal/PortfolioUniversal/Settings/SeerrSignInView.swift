import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An account's Seerr page while it isn't signed in: Seerr's address and port, then the username and
/// password to sign in to it with, whose placeholders name the account's own, which they sign in as while
/// they're left empty, with no password, and a button at the bottom that signs in, as the address form's
/// connects (`SeerrAddressForm`). Headed as the page is; once it's signed in, the page is Seerr's menu.
struct SeerrSignInView: View {
    @State private var viewModel: SeerrSignInViewModel
    /// What heads the page.
    let header: SettingsViewModel.PageHeader?
    @FocusState private var focus: Field?

    init(settings: SettingsViewModel, account: ProfileID, header: SettingsViewModel.PageHeader?) {
        _viewModel = State(initialValue: settings.makeSeerrSignIn(for: account))
        self.header = header
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        Form {
            if let header {
                Section {
                    EmptyView()
                } header: {
                    SettingsPageHeaderView(header: header)
                }
            }
            Section {
                TextField("Address", text: $viewModel.address.host, prompt: Text(verbatim: SeerrAddressForm.Metrics.hostPrompt))
                    .focused($focus, equals: .host)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.next)
                    #endif
                    .onSubmit { focus = .port }
                    .accessibilityIdentifier("seerrSignIn.address")
                TextField("Port", text: $viewModel.address.port, prompt: Text(verbatim: "\(SeerrAddressFields.defaultPort)"))
                    .focused($focus, equals: .port)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .onSubmit { focus = .username }
                    .accessibilityIdentifier("seerrSignIn.port")
            } header: {
                Text("Seerr")
            } footer: {
                Text(viewModel.addressDescription)
            }
            .disabled(viewModel.isSigningIn)
            Section {
                TextField("Username", text: $viewModel.username, prompt: Text(viewModel.usernamePlaceholder))
                    .focused($focus, equals: .username)
                    .textContentType(.username)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.emailAddress)
                    .submitLabel(.next)
                    #endif
                    .onSubmit { focus = .password }
                    .accessibilityIdentifier("seerrSignIn.username")
                SecureField("Password", text: $viewModel.password, prompt: Text(viewModel.passwordPlaceholder))
                    .focused($focus, equals: .password)
                    .textContentType(.password)
                    .onSubmit(signIn)
                    .accessibilityIdentifier("seerrSignIn.password")
            } header: {
                Text("Account")
            } footer: {
                #if os(macOS)
                // As System Settings puts a group's button: under it, at its trailing end.
                VStack(alignment: .trailing, spacing: Metrics.footerSpacing) {
                    accountFooter
                        .frame(maxWidth: .infinity, alignment: .leading)
                    signInButton
                        .keyboardShortcut(.defaultAction)
                }
                #else
                accountFooter
                #endif
            }
            .disabled(viewModel.isSigningIn)
            #if os(iOS)
            Section {
                signInButton
                    .buttonStyle(.borderedProminent)
                    .buttonSizing(.flexible)
                    .controlSize(.large)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            #endif
        }
        .formStyle(.grouped)
        .autocorrectionDisabled()
        .onAppear {
            if viewModel.address.host.isEmpty { focus = .host }
        }
    }

    /// What signing in asks for, and why the last attempt didn't work.
    private var accountFooter: some View {
        VStack(alignment: .leading, spacing: Metrics.footerSpacing) {
            Text(viewModel.prompt)
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("seerrSignIn.error")
            }
        }
    }

    private var signInButton: some View {
        Button(action: signIn) {
            if viewModel.isSigningIn {
                HStack(spacing: Metrics.progressSpacing) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Signing In…")
                }
            } else {
                Text("Sign In")
            }
        }
        .disabled(!viewModel.canSignIn)
        .accessibilityIdentifier("seerrSignIn.signIn")
    }

    private func signIn() {
        guard viewModel.canSignIn else { return }
        focus = nil
        Task { await viewModel.signIn() }
    }
}

extension SeerrSignInView {
    enum Field: Hashable {
        case host, port, username, password
    }

    struct Metrics {
        static let footerSpacing: CGFloat = 12
        static let progressSpacing: CGFloat = 8
    }
}
