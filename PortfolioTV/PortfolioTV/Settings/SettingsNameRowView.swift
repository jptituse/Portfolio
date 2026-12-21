import PortfolioSharedUI
import SwiftUI

/// Someone's name under their picture atop Profile & Accounts, typed in place (the owner's ask: "a
/// borderless text input that shows a little edit symbol"): their name, centered on its own, and a pencil
/// at its trailing end (the owner's ask: "make the profile name under the picture centered just like we
/// did for macOS … it should be the name only"), with no field drawn around them until it has focus, when
/// a platter lifts behind them as a row's does. Selecting
/// it opens the system's keyboard with the name, and what's typed is saved once it's done, or let go of
/// if it's left empty. tvOS's keyboard has no selection to start on, so it opens with the name to change.
struct SettingsNameRowView: View {
    let row: SettingsMenu.Row
    let save: (String) -> Void

    @State private var text: String
    @FocusState private var isFocused: Bool

    init(row: SettingsMenu.Row, save: @escaping (String) -> Void) {
        self.row = row
        self.save = save
        _text = State(initialValue: row.value ?? "")
    }

    var body: some View {
        HStack(spacing: Metrics.spacing) {
            // As wide as the pencil, unseen, so the name alone is centered, and the platter behind it is
            // as wide either side.
            pencil.hidden()
            TextField(row.title, text: $text)
                .textFieldStyle(.plain)
                .fixedSize()
                .multilineTextAlignment(.center)
                .focused($isFocused)
                .onSubmit(commit)
            pencil
        }
        .font(Metrics.font)
        .lineLimit(1)
        .foregroundStyle(isFocused ? Color.black : Color.primary)
        .padding(.horizontal, Metrics.horizontalPadding)
        .padding(.vertical, Metrics.verticalPadding)
        .background {
            Capsule()
                .fill(Color.white)
                .opacity(isFocused ? 1 : 0)
                .shadow(color: .black.opacity(isFocused ? Metrics.shadowOpacity : 0), radius: Metrics.shadowRadius, y: Metrics.shadowOffset)
        }
        .scaleEffect(isFocused ? Metrics.focusedScale : 1)
        .animation(Metrics.lift, value: isFocused)
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .onChange(of: isFocused) { _, isFocused in
            if !isFocused { commit() }
        }
        .onChange(of: row.value) { _, name in
            if !isFocused { text = name ?? "" }
        }
        .accessibilityLabel(row.title)
    }

    private var pencil: some View {
        Image(systemName: "pencil")
            .font(Metrics.symbolFont)
            .foregroundStyle(isFocused ? Color.black.opacity(Metrics.focusedSymbolOpacity) : Color.secondary)
            .accessibilityHidden(true)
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

extension SettingsNameRowView {
    /// All mine: the name as large as a page's title, its platter as the menus' own lift.
    struct Metrics {
        static let font = Font.title2.bold()
        static let symbolFont = Font.title3
        static let spacing: CGFloat = 16
        static let horizontalPadding: CGFloat = 32
        static let verticalPadding: CGFloat = 12
        static let focusedScale: CGFloat = 1.05
        static let focusedSymbolOpacity: CGFloat = 0.6
        static let shadowOpacity: CGFloat = 0.3
        static let shadowRadius: CGFloat = 14
        static let shadowOffset: CGFloat = 8
        static let lift = Animation.smooth(duration: 0.2)
    }
}
