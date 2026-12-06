import PortfolioSharedUI
import SwiftUI

/// Who a Settings menu credits, under its rows, such as TMDb in About: their logo, small, far less
/// prominent than the menu's title or the tile beside it, and their notice beneath it in the menus'
/// header gray. It takes no focus.
struct SettingsCreditView: View {
    let credit: SettingsMenu.Credit

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            Image(credit.logo)
                .resizable()
                .scaledToFit()
                .frame(height: Metrics.logoHeight)
                .accessibilityLabel(credit.name)
            Text(credit.notice)
                .font(Metrics.noticeFont)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Metrics.topPadding)
        .padding(.horizontal, SettingsRowView.Metrics.inset)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.credit")
    }
}

extension SettingsCreditView {
    struct Metrics {
        /// About a line of the notice tall: the logo credits, it doesn't brand.
        static let logoHeight: CGFloat = 28
        static let spacing: CGFloat = 16
        /// As far below the last row as a section's header sits below the section before.
        static let topPadding: CGFloat = SettingsMenuView.Metrics.headerTopPadding + 10
        static let noticeFont = Font.caption2
    }
}
