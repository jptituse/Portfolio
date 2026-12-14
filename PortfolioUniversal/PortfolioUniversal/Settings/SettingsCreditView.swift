import PortfolioSharedUI
import SwiftUI

/// Who a Settings menu credits, under its rows, such as TMDb in About: their logo, small, far less
/// prominent than Portfolio's own icon atop the page, and their notice beneath it, as a footer.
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
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textCase(nil)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.credit")
    }
}

extension SettingsCreditView {
    struct Metrics {
        /// About a line of the notice tall: the logo credits, it doesn't brand.
        static let logoHeight: CGFloat = 14
        static let spacing: CGFloat = 8
    }
}
