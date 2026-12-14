import SwiftUI

/// A badge in a box, as the TV app's: a content rating ("PG-13") or a file's format ("4K"), a little
/// smaller than the line it's in, so the box fits it.
struct DetailBadgeView: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.app(.caption2).weight(.semibold))
            .padding(.horizontal, Metrics.horizontalPadding)
            .padding(.vertical, Metrics.verticalPadding)
            .overlay(RoundedRectangle(cornerRadius: Metrics.cornerRadius).stroke(lineWidth: Metrics.lineWidth))
            .fixedSize()
    }
}

extension DetailBadgeView {
    struct Metrics {
        static let horizontalPadding: CGFloat = 4
        static let verticalPadding: CGFloat = 1
        static let cornerRadius: CGFloat = 3
        static let lineWidth: CGFloat = 1
    }
}
