import PortfolioSharedUI
import SwiftUI

/// Atop a Settings menu's page, as the system's Settings heads its own: the menu's icon, its title and
/// what it's for, centered; or what it's for alone, for a menu without an icon of its own, such as a
/// menu of choices.
struct SettingsPageHeaderView: View {
    let header: SettingsViewModel.PageHeader

    var body: some View {
        Group {
            if header.icon == nil {
                summary
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: Metrics.spacing) {
                    if let icon = header.icon {
                        SettingsIconView(icon: icon, size: SettingsIconView.Metrics.headerSize)
                    }
                    if let title = header.title {
                        Text(title)
                            .font(.title2)
                            .bold()
                            .foregroundStyle(.primary)
                            .accessibilityAddTraits(.isHeader)
                    }
                    summary
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Metrics.verticalPadding)
            }
        }
        .textCase(nil)
    }

    @ViewBuilder private var summary: some View {
        if let summary = header.summary {
            Text(summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension SettingsPageHeaderView {
    struct Metrics {
        static let spacing: CGFloat = 8
        static let verticalPadding: CGFloat = 8
    }
}
