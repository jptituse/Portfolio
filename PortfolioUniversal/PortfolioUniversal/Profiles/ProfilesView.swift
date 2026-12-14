import PortfolioSharedUI
import SwiftUI

/// Everything before a profile is open: the profile picker, or for a fresh install, adding a server.
/// The steps are the shared `ProfilesViewModel`'s, as on the TV. Settings shows the same steps in a sheet
/// to add a server or an account, with Cancel.
struct ProfilesView: View {
    @State private var viewModel: ProfilesViewModel
    /// Leaves the steps without adding anything, as Settings' sheet does: nil before a profile is open.
    private let cancel: (() -> Void)?

    init(viewModel: ProfilesViewModel, cancel: (() -> Void)? = nil) {
        _viewModel = State(initialValue: viewModel)
        self.cancel = cancel
    }

    var body: some View {
        NavigationStack(path: $viewModel.path) {
            first
                .toolbar { cancelItem }
                .navigationDestination(for: ProfilesViewModel.Step.self) { step in
                    view(for: step)
                        #if os(macOS)
                        // A Mac's sheet has no swipe down, and Escape needs a button to press.
                        .toolbar { cancelItem }
                        #endif
                }
        }
    }

    @ToolbarContentBuilder private var cancelItem: some ToolbarContent {
        if let cancel {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel", action: cancel)
            }
        }
    }

    @ViewBuilder private var first: some View {
        switch viewModel.first {
        case .picker(let picker): ProfilePickerView(viewModel: picker)
        case .welcome: welcome
        case .servers(let servers): ServerPickerView(viewModel: servers)
        }
    }

    @ViewBuilder private func view(for step: ProfilesViewModel.Step) -> some View {
        switch step {
        case .servers(let servers): ServerPickerView(viewModel: servers)
        case .welcome: welcome
        case .server(let server): ServerConnectionView(viewModel: server)
        case .users(let users): UserPickerView(viewModel: users)
        case .signIn(let signIn): SignInView(viewModel: signIn)
        }
    }

    private var welcome: some View {
        #if DEBUG
        WelcomeView(addServer: viewModel.addServerByAddress, continueWithSampleSession: viewModel.continueWithSampleSession)
        #else
        WelcomeView(addServer: viewModel.addServerByAddress)
        #endif
    }
}
