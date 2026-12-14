import PhotosUI
import PortfolioShared
import PortfolioSharedUI
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// What Settings presents over its menus: a question before something that can't be undone, a
    /// value to type, adding a server or an account, picking the account to sign in to Seerr with, and
    /// choosing a photo for someone's picture.
    func settingsPresentations(_ viewModel: SettingsViewModel) -> some View {
        modifier(SettingsPresentationsModifier(viewModel: viewModel))
    }
}

/// Settings' questions and text as alerts, as the TV has them, and adding an account and Seerr's
/// sign-in as sheets, where the TV covers the screen. The sheets are onboarding's screens, at the app's
/// sizes, though a Mac's Settings window is at macOS's own. Each sheet has Cancel, which a Mac's needs: it
/// can't be swiped away. A photo for someone's picture comes from the system's photo picker, and on a
/// Mac from an image file too (`SettingsViewModel.photoRequest`).
private struct SettingsPresentationsModifier: ViewModifier {
    @Bindable var viewModel: SettingsViewModel
    /// The photo chosen in the picker, until it's loaded.
    @State private var chosenPhoto: PhotosPickerItem?
    /// Whose picture the photo is for: the request goes as the picker does, which can be before what
    /// was chosen comes.
    @State private var photoProfile: ProfileID?

    func body(content: Content) -> some View {
        content
            .alert(
                viewModel.confirmation?.title ?? "",
                isPresented: Binding { viewModel.confirmation != nil } set: { if !$0 { viewModel.confirmation = nil } },
                presenting: viewModel.confirmation
            ) { confirmation in
                ForEach(confirmation.actions) { action in
                    Button(action.title, role: action.isDestructive ? .destructive : nil, action: action.perform)
                }
                Button(confirmation.actions.isEmpty ? "OK" : "Cancel", role: .cancel) {}
            } message: { confirmation in
                Text(confirmation.message)
            }
            .alert(
                viewModel.textEdit?.title ?? "",
                isPresented: Binding { viewModel.textEdit != nil } set: { if !$0 { viewModel.textEdit = nil } },
                presenting: viewModel.textEdit
            ) { edit in
                if edit.isSecure {
                    SecureField(edit.title, text: $viewModel.textDraft)
                        .textContentType(.password)
                    Button("Sign In", action: edit.save)
                        .keyboardShortcut(.defaultAction)
                } else {
                    TextField(edit.title, text: $viewModel.textDraft)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                    Button("Save", action: edit.save)
                        .keyboardShortcut(.defaultAction)
                }
                Button("Cancel", role: .cancel) {}
            } message: { edit in
                Text(edit.message)
            }
            .sheet(isPresented: Binding { viewModel.adding != nil } set: { if !$0 { viewModel.adding = nil } }) {
                if let adding = viewModel.adding {
                    ProfilesView(viewModel: adding) { viewModel.adding = nil }
                        .appTextAndControls()
                        .sheetSize()
                }
            }
            .sheet(isPresented: Binding { viewModel.seerrSignIn != nil } set: { if !$0 { viewModel.seerrSignIn = nil } }) {
                if let seerrSignIn = viewModel.seerrSignIn {
                    SeerrAccountPickerView(viewModel: seerrSignIn) { viewModel.seerrSignIn = nil }
                        .appTextAndControls()
                        .sheetSize()
                }
            }
            .photosPicker(
                isPresented: Binding { viewModel.photoRequest?.source == .library } set: { if !$0 { viewModel.photoRequest = nil } },
                selection: $chosenPhoto,
                matching: .images
            )
            #if os(macOS)
            .fileImporter(
                isPresented: Binding { viewModel.photoRequest?.source == .file } set: { if !$0 { viewModel.photoRequest = nil } },
                allowedContentTypes: [.image]
            ) { result in
                guard case .success(let url) = result, let profile = photoProfile else { return }
                Task { await viewModel.setPicture(photo: Self.contents(of: url), for: profile) }
            }
            #endif
            .onChange(of: viewModel.photoRequest) { _, request in
                if let request { photoProfile = request.profile }
            }
            .onChange(of: chosenPhoto) { _, item in
                guard let item, let profile = photoProfile else { return }
                chosenPhoto = nil
                Task {
                    let photo = try? await item.loadTransferable(type: Data.self)
                    await viewModel.setPicture(photo: photo, for: profile)
                }
            }
            #if DEBUG
            .onAppear(perform: useSampleSeerrIfAsked)
            #endif
    }

    #if os(macOS)
    /// What's in a file chosen from outside the app's sandbox.
    private static func contents(of url: URL) -> Data? {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }
    #endif

    #if DEBUG
    /// UI tests of signing in to Seerr ask for a Seerr made believe, as on the TV: the sample session
    /// has no Seerr.
    private func useSampleSeerrIfAsked() {
        if ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_SEERR_SIGN_IN"] != nil {
            viewModel.useSampleSeerr()
        }
    }
    #endif
}

private extension View {
    /// A Mac's sheet is as big as what's in it, and the profiles' tiles scroll: room for a few of them.
    func sheetSize() -> some View {
        #if os(macOS)
        frame(minWidth: SettingsPresentationsModifier.Metrics.sheetSize.width, minHeight: SettingsPresentationsModifier.Metrics.sheetSize.height)
        #else
        self
        #endif
    }
}

extension SettingsPresentationsModifier {
    struct Metrics {
        static let sheetSize = CGSize(width: 600, height: 560)
    }
}
