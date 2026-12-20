import PortfolioSharedUI
import SwiftUI

/// Someone drawn large atop a Settings page, the open profile atop Profile & Accounts (the owner's ask:
/// "your profile picture with an edit overlay, profile name"), as the system's Settings heads its account's
/// page: their picture, with Edit across its bottom while tapping it opens the pictures to choose; their
/// name under it, typed in place (`SettingsNameField`); and what to do about them under that, such as
/// Switch Profile, as borderless buttons (the owner's ask: "bellow the profile name and picture instead of
/// the 'server' name because a profile doesn't belong to a server"), centered.
struct SettingsProfileHeaderView: View {
    /// Someone drawn large, then the rest of their section: their name, and what to do about them.
    let section: SettingsMenu.Section
    let pictureURL: URL?
    let initials: String

    var body: some View {
        let profile = section.rows[0]
        VStack(spacing: Metrics.spacing) {
            Button {
                profile.select?()
            } label: {
                AvatarView(pictureURL: pictureURL, initials: initials)
                    .frame(width: Metrics.pictureSize, height: Metrics.pictureSize)
                    .overlay(alignment: .bottom) {
                        if profile.select != nil {
                            Text("Edit")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: Metrics.pictureSize * Metrics.bandShare)
                                .background(.black.opacity(Metrics.bandOpacity))
                        }
                    }
                    .clipShape(.circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(profile.select == nil)
            .accessibilityLabel(profile.select == nil ? "\(profile.title)’s Picture" : "Edit Picture")
            .accessibilityIdentifier("settings.\(profile.id)")
            VStack(spacing: Metrics.textSpacing) {
                let name = section.rows.first { if case .name = $0.kind { true } else { false } }
                if let name, case .name(let save) = name.kind {
                    SettingsNameField(row: name, save: save)
                        .accessibilityIdentifier("settings.\(name.id)")
                } else {
                    Text(profile.title)
                        .font(Metrics.nameFont)
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(.isHeader)
                }
                ForEach(section.rows.dropFirst().filter { row in
                    if case .name = row.kind { false } else { true }
                }) { row in
                    Button(row.title) { row.select?() }
                        .buttonStyle(.borderless)
                        .font(.subheadline.weight(.medium))
                        .disabled(row.select == nil)
                        .accessibilityIdentifier("settings.\(row.id)")
                }
            }
            .lineLimit(1)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Metrics.verticalPadding)
        .textCase(nil)
    }
}

extension SettingsProfileHeaderView {
    /// About the system's Settings' account picture, and its Edit band (mine).
    struct Metrics {
        static let pictureSize: CGFloat = 96
        static let bandShare: CGFloat = 0.28
        static let bandOpacity: CGFloat = 0.45
        static let spacing: CGFloat = 10
        static let textSpacing: CGFloat = 4
        static let verticalPadding: CGFloat = 8
        static let nameFont = Font.title2.bold()
    }
}

/// Someone's name under their picture, typed in place (the owner's ask: "a borderless text input that shows
/// a little edit symbol somewhere that auto selects the entire current user name, you should still be able
/// to just click in it and start typing though"): their name, with no field drawn around it, centered on
/// its own, and a pencil hanging off its trailing end (the owner's ask: "Center the name only and then let
/// the edit button be trailing"). Clicking or tapping in it selects the whole name, so typing replaces it; what's typed is saved once
/// it's submitted or the field loses focus, and a name left empty goes back to what it was.
struct SettingsNameField: View {
    let row: SettingsMenu.Row
    let save: (String) -> Void

    @State private var text: String
    @State private var selection: TextSelection?
    @FocusState private var isFocused: Bool

    init(row: SettingsMenu.Row, save: @escaping (String) -> Void) {
        self.row = row
        self.save = save
        _text = State(initialValue: row.value ?? "")
    }

    var body: some View {
        TextField(row.title, text: $text, selection: $selection)
            .textFieldStyle(.plain)
            // A Mac's Form puts a field's title in front of it as a label; under the picture, it's plain.
            .labelsHidden()
            .font(SettingsProfileHeaderView.Metrics.nameFont)
            .multilineTextAlignment(.center)
            .fixedSize()
            .focused($isFocused)
            #if os(iOS)
            .submitLabel(.done)
            #endif
            .onSubmit { isFocused = false }
            // The pencil hangs off the name's trailing end, so the name alone is centered (the owner's ask).
            .overlay(alignment: .trailing) {
                Image(systemName: "pencil")
                    .font(Metrics.symbolFont)
                    .foregroundStyle(.secondary)
                    .contentShape(.rect)
                    .onTapGesture { isFocused = true }
                    .accessibilityHidden(true)
                    .alignmentGuide(.trailing) { $0[.leading] - Metrics.spacing }
            }
            .onChange(of: isFocused) { _, isFocused in
                if isFocused {
                    selectAll()
                } else {
                    commit()
                }
            }
            .onChange(of: row.value) { _, name in
                if !isFocused { text = name ?? "" }
            }
            .accessibilityLabel(row.title)
    }

    /// The whole name, once the click or tap that focused the field has placed its caret.
    private func selectAll() {
        Task { @MainActor in
            await Task.yield()
            guard isFocused else { return }
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
    }

    /// Saves what's typed, trimmed, or puts the name back if nothing is.
    private func commit() {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            text = row.value ?? ""
            return
        }
        text = name
        save(name)
    }
}

extension SettingsNameField {
    /// Mine.
    struct Metrics {
        static let spacing: CGFloat = 6
        static let symbolFont = Font.body.weight(.semibold)
    }
}
