import PortfolioSharedUI
import SwiftUI

/// Everything before a profile is open: the profile picker, or for a fresh install, adding a server.
/// The steps are the shared `ProfilesViewModel`'s, as on the TV.
struct ProfilesView: View {
    @State private var viewModel: ProfilesViewModel

    init(viewModel: ProfilesViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        NavigationStack(path: $viewModel.path) {
            first
                .navigationDestination(for: ProfilesViewModel.Step.self) { step in
                    view(for: step)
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
