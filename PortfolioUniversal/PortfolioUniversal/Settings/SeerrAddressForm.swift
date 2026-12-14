import PortfolioSharedUI
import SwiftUI

/// Seerr's address and port, typed in two fields, with a button at the bottom that connects Seerr there
/// (the owner's ask, in place of a row whose button asked for the address in an alert). It's Seerr's own
/// page while none is connected, headed as the page is, and then turns into Seerr's menu, its account
/// picker over it; once one is, it's the page Seerr's Address row opens, which goes back once Seerr is
/// connected at the address typed.
struct SeerrAddressForm: View {
    let viewModel: SettingsViewModel
    /// What heads Seerr's own page, while none is connected.
    let header: SettingsViewModel.PageHeader?

    /// What's typed, starting on where Seerr is.
    @State private var fields: SeerrAddressFields
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    init(viewModel: SettingsViewModel, header: SettingsViewModel.PageHeader?) {
        self.viewModel = viewModel
        self.header = header
        _fields = State(initialValue: viewModel.seerrAddressFields)
    }

    var body: some View {
        Form {
            if let header {
                Section {
                    EmptyView()
                } header: {
                    SettingsPageHeaderView(header: header)
                }
            }
            Section {
                TextField("Address", text: $fields.host, prompt: Text(verbatim: Metrics.hostPrompt))
                    .focused($focus, equals: .host)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.next)
                    #endif
                    .onSubmit { focus = .port }
                    .accessibilityIdentifier("settings.seerrAddress.host")
                TextField("Port", text: $fields.port, prompt: Text(verbatim: "\(SeerrAddressFields.defaultPort)"))
                    .focused($focus, equals: .port)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .onSubmit(connect)
                    .accessibilityIdentifier("settings.seerrAddress.port")
            } footer: {
                #if os(macOS)
                // As System Settings puts a group's button: under it, at its trailing end.
                VStack(alignment: .trailing, spacing: Metrics.footerSpacing) {
                    description
                        .frame(maxWidth: .infinity, alignment: .leading)
                    connectButton
                        .keyboardShortcut(.defaultAction)
                }
                #else
                description
                #endif
            }
            .autocorrectionDisabled()
            .disabled(viewModel.isConnectingSeerr)
            #if os(iOS)
            Section {
                connectButton
                    .buttonStyle(.borderedProminent)
                    .buttonSizing(.flexible)
                    .controlSize(.large)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            #endif
        }
        .formStyle(.grouped)
        .onAppear {
            if header != nil, fields.host.isEmpty { focus = .host }
        }
    }

    private var description: some View {
        Text(viewModel.seerrAddressFieldsDescription)
    }

    private var connectButton: some View {
        Button(action: connect) {
            if viewModel.isConnectingSeerr {
                HStack(spacing: Metrics.progressSpacing) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Connecting…")
                }
            } else {
                Text("Connect")
            }
        }
        .disabled(!canConnect)
        .accessibilityIdentifier("settings.seerrAddress.connect")
    }

    /// Whether there's an address to connect to that isn't where Seerr is already, and nothing's
    /// connecting.
    private var canConnect: Bool {
        !viewModel.isConnectingSeerr && !fields.address.isEmpty
            && (!viewModel.isSeerrConnected || fields.address != viewModel.seerrAddressFields.address)
    }

    private func connect() {
        guard canConnect else { return }
        focus = nil
        let isChanging = header == nil
        Task {
            if await viewModel.connectSeerr(fields), isChanging { dismiss() }
        }
    }
}

extension SeerrAddressForm {
    enum Field: Hashable {
        case host, port
    }

    struct Metrics {
        static let hostPrompt = "seerr.example.com"
        static let footerSpacing: CGFloat = 12
        static let progressSpacing: CGFloat = 8
    }
}
