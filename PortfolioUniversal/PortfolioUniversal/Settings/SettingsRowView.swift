import PortfolioSharedUI
import SwiftUI

/// A row of a Settings menu, drawn as the system's settings lists draw its kind: a link with its value
/// that opens a menu, a switch, a choice checked once it's made, or a value. Doing something is a row
/// in the tint color on iPhone and iPad, and a push button on a Mac, as System Settings has them.
/// Its icon leads it, and its description sits under its title. One that opens a page is a link to it,
/// whatever its kind.
struct SettingsRowView: View {
    let row: SettingsMenu.Row
    let icon: SettingsIcon?
    let subtitle: String?
    /// The page it opens (`SettingsViewModel.page(openedBy:in:)`).
    var opens: SettingsMenu.ID?

    var body: some View {
        content
            .accessibilityIdentifier("settings.\(row.id)")
    }

    @ViewBuilder private var content: some View {
        if let opens {
            NavigationLink(value: opens) {
                LabeledContent {
                    value
                } label: {
                    label
                }
            }
        } else {
            kind
        }
    }

    @ViewBuilder private var kind: some View {
        switch row.kind {
        case .submenu:
            button
        case .setting:
            Toggle(isOn: Binding { row.isOn ?? false } set: { isOn in
                if isOn != row.isOn { row.select?() }
            }) {
                label
            }
        case .choice(let isChosen):
            Button {
                row.select?()
            } label: {
                HStack {
                    label
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                        .opacity(isChosen ? 1 : 0)
                }
                .contentShape(.rect)
            }
            #if os(macOS)
            // The whole row, not a push button.
            .buttonStyle(.plain)
            #endif
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        case .info:
            LabeledContent {
                value
            } label: {
                label
            }
        case .text:
            editable
        case .action, .destructive, .profile, .name:
            button
        }
    }

    /// Its title, with its icon and the line under it.
    @ViewBuilder private var label: some View {
        if let icon {
            Label {
                titles
            } icon: {
                SettingsIconView(icon: icon, size: SettingsIconView.Metrics.rowSize)
            }
        } else {
            titles
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: Metrics.subtitleSpacing) {
            Text(row.title)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var value: some View {
        if let value = row.value {
            Text(value)
                .foregroundStyle(.secondary)
        }
    }

    private var role: ButtonRole? {
        if case .destructive = row.kind { .destructive } else { nil }
    }

    #if os(macOS)
    /// A push button at the row's end, as a Mac's System Settings has them, what it shows beside it.
    private var button: some View {
        LabeledContent {
            HStack {
                value
                Button(row.title, role: role) { row.select?() }
                    .disabled(row.select == nil)
                    .modifier(DestructiveTint(isDestructive: role == .destructive))
            }
        } label: {
            if let subtitle {
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Red, for what can't be undone (the owner's ask: "Remove all servers should have a destructive tint
    /// in macOS"): a Mac's push button ignores its role's color, and tints only once it's prominent.
    private struct DestructiveTint: ViewModifier {
        let isDestructive: Bool

        func body(content: Content) -> some View {
            if isDestructive {
                content
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            } else {
                content
            }
        }
    }

    /// Its value with a button that asks for a new one.
    private var editable: some View {
        LabeledContent {
            HStack {
                value
                Button("Edit…") { row.select?() }
                    .disabled(row.select == nil)
            }
        } label: {
            label
        }
    }
    #else
    /// The whole row is the button, in the tint color, or red if it can't be undone. One with nothing to
    /// do for now, such as Seerr's Sign Out while the server signs them in, has its title dimmed, as the
    /// system dims a disabled button's: the label of a `LabeledContent` in a list stays the primary color
    /// otherwise, so it looked like any other row.
    private var button: some View {
        Button(role: role) {
            row.select?()
        } label: {
            LabeledContent {
                value
            } label: {
                label
                    .modifier(Unavailable(isUnavailable: row.select == nil))
            }
        }
        .disabled(row.select == nil)
    }

    /// A title dimmed while its row can't be chosen.
    private struct Unavailable: ViewModifier {
        let isUnavailable: Bool

        func body(content: Content) -> some View {
            if isUnavailable {
                content.foregroundStyle(.tertiary)
            } else {
                content
            }
        }
    }

    /// Its value, which tapping asks for anew.
    private var editable: some View {
        Button {
            row.select?()
        } label: {
            LabeledContent {
                HStack(spacing: Metrics.chevronSpacing) {
                    value
                    Image(systemName: "chevron.forward")
                        .font(.footnote.bold())
                        .foregroundStyle(.tertiary)
                }
            } label: {
                label
                    .foregroundStyle(.primary)
            }
        }
        .disabled(row.select == nil)
    }
    #endif
}

extension SettingsRowView {
    struct Metrics {
        static let subtitleSpacing: CGFloat = 2
        static let chevronSpacing: CGFloat = 6
    }
}
