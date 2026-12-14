import PortfolioSharedUI
import SwiftUI

/// A row of a Settings menu, drawn as the system draws its kind: a toggle, a choice with a checkmark,
/// a value with a chevron, or a button.
struct SettingsRowView: View {
    let row: SettingsMenu.Row

    var body: some View {
        switch row.kind {
        case .setting where row.value == onValue || row.value == offValue:
            Toggle(row.title, isOn: Binding(get: { row.value == onValue }, set: { _ in row.select?() }))
        case .info:
            LabeledContent(row.title, value: row.value ?? "")
        case .destructive:
            Button(row.title, role: .destructive) { row.select?() }
        default:
            Button {
                row.select?()
            } label: {
                HStack {
                    Text(row.title)
                        .foregroundStyle(.primary)
                    Spacer()
                    if let value = row.value {
                        Text(value)
                            .foregroundStyle(.secondary)
                    }
                    accessory
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(row.select == nil)
        }
    }

    @ViewBuilder private var accessory: some View {
        switch row.kind {
        case .submenu, .text:
            Image(systemName: "chevron.forward")
                .foregroundStyle(.tertiary)
                .font(.footnote.bold())
        case .choice(let isChosen):
            Image(systemName: "checkmark")
                .foregroundStyle(.tint)
                .opacity(isChosen ? 1 : 0)
        default:
            EmptyView()
        }
    }

    private var onValue: String { String(localized: "On") }
    private var offValue: String { String(localized: "Off") }
}
