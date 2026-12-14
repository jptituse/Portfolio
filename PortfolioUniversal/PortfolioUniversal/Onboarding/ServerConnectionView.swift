import PortfolioSharedUI
import SwiftUI

/// The server's address and port. Without a scheme it tries HTTPS, then HTTP on 8096 (`ServerAddress`).
struct ServerConnectionView: View {
    @Bindable var viewModel: ServerConnectionViewModel

    var body: some View {
        OnboardingFormView {
            VStack(spacing: Metrics.headerSpacing) {
                Image(systemName: "server.rack")
                    .font(.system(size: Metrics.symbolSize, weight: .light))
                Text("Add a Server")
                    .font(.app(.largeTitle))
                    .bold()
                Text("Enter your Jellyfin server's address, such as jellyfin.example.com or 192.168.1.20.")
                    .foregroundStyle(.secondary)
            }
        } content: {
            TextField("Address", text: $viewModel.address)
                .autocorrectionDisabled()
                #if os(iOS)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                #endif
                .onSubmit(connect)
            TextField("Port (Optional)", text: $viewModel.port)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .onSubmit(connect)
            Button(action: connect) {
                Group {
                    if viewModel.isConnecting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Connect")
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.actions)
            .keyboardShortcut(.defaultAction)
            .disabled(!viewModel.canConnect || viewModel.isConnecting)
            if let errorMessage = viewModel.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        }
        .navigationTitle("Add a Server")
        .toolbarTitleDisplayMode(.inline)
    }

    private func connect() {
        guard viewModel.canConnect, !viewModel.isConnecting else { return }
        Task { await viewModel.connect() }
    }
}

extension ServerConnectionView {
    struct Metrics {
        static let headerSpacing: CGFloat = 10
        static let symbolSize: CGFloat = 48
    }
}
