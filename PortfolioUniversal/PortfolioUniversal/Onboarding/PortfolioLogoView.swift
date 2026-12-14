import SwiftUI

/// Portfolio's icon, its corners rounded as the system rounds an app's.
struct PortfolioLogoView: View {
    var body: some View {
        Image(.portfolioIcon)
            .resizable()
            .scaledToFit()
            .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            .accessibilityLabel("Portfolio")
    }
}

extension PortfolioLogoView {
    struct Metrics {
        static let cornerRadius: CGFloat = 28
    }
}
