import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A request in Requests' list: its title's poster, then its title, the seasons it asks for and whether in
/// 4K, who asked and when, and where it has got to wherever the filter doesn't say, in a capsule, as Seerr's
/// own requests list has them.
struct MediaRequestRowView: View {
    let title: String
    let askedFor: String?
    let requester: String?
    let status: String?
    let posterURL: URL?

    var body: some View {
        HStack(spacing: Metrics.spacing) {
            RemoteImageView(url: posterURL) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                ImagePlaceholderView()
            }
            .frame(width: Metrics.posterSize.width, height: Metrics.posterSize.height)
            .clipShape(.rect(cornerRadius: Metrics.posterCornerRadius, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Metrics.lineSpacing) {
                Text(title)
                    .font(.app(.headline))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                if let askedFor {
                    Text(askedFor)
                        .font(.app(.subheadline))
                        .foregroundStyle(.primary)
                }
                if let requester {
                    Text(requester)
                        .font(.app(.subheadline))
                        .foregroundStyle(.secondary)
                }
                if let status {
                    Text(status)
                        .font(.app(.caption).weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Metrics.badgeHorizontalPadding)
                        .padding(.vertical, Metrics.badgeVerticalPadding)
                        .background(.fill.tertiary, in: .capsule)
                        .padding(.top, Metrics.badgeTopPadding)
                }
            }
            Spacer(minLength: 0)
            #if os(iOS)
            // As a row that opens a page has, on iPhone and iPad.
            Image(systemName: "chevron.forward")
                .font(.app(.footnote).weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            #endif
        }
        .padding(.vertical, Metrics.verticalPadding)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

extension MediaRequestRowView {
    struct Metrics {
        static var posterSize: CGSize {
            #if os(macOS)
            CGSize(width: 56, height: 84)
            #else
            CGSize(width: 60, height: 90)
            #endif
        }
        static let posterCornerRadius: CGFloat = 8
        static let spacing: CGFloat = 14
        static let lineSpacing: CGFloat = 3
        static let verticalPadding: CGFloat = 4
        static let badgeHorizontalPadding: CGFloat = 8
        static let badgeVerticalPadding: CGFloat = 3
        static let badgeTopPadding: CGFloat = 3
    }
}
