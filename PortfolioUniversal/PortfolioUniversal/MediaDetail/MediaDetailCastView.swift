import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An item's cast, then its crew, in a row of circles scrolled by hand, each opening the person's page
/// where there's one to open (`MediaDetailViewModel.opensPeople`). Lazy, as a film's can run to a
/// hundred, each with its picture to fetch.
struct MediaDetailCastView: View {
    let page: MediaDetailViewModel

    @Environment(\.openPage) private var openPage
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            SectionTitleView(title: String(localized: "Cast & Crew"))
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Metrics.spacing) {
                    ForEach(page.people) { person in
                        MediaDetailPersonView(
                            name: person.name,
                            role: person.role,
                            pictureURL: page.pictureURL(of: person, pixelSize: pixelSize),
                            onSelect: page.opensPeople ? { openPage(person.credit.person) } : nil
                        )
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, ShelfView.Metrics.margin)
                .padding(.vertical, ShelfView.Metrics.liftRoom)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private var pixelSize: CGSize {
        let side = MediaDetailPersonView.Metrics.size * displayScale
        return CGSize(width: side, height: side)
    }
}

extension MediaDetailCastView {
    struct Metrics {
        static let titleSpacing: CGFloat = 4
        static let spacing: CGFloat = 12
    }
}
