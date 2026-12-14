import PortfolioShared
import PortfolioSharedUI

/// The whole of a text a page cuts short, as its popover shows it: an item's overview, a column of facts,
/// or someone's biography, with a title and, small and gray, a subtitle.
struct MediaDetailPanel: Hashable {
    let title: String
    var subtitle: String?
    var text: String?
    var facts: [MediaDetailViewModel.Fact] = []

    /// The item's title, its genres, then its tagline and overview, as About's tile opens it.
    static func overview(of page: MediaDetailViewModel) -> Self {
        let text = [page.tagline, page.overview].compactMap(\.self).joined(separator: "\n\n")
        return MediaDetailPanel(title: page.item.name, subtitle: page.genres, text: text.isEmpty ? nil : text)
    }

    /// A column of facts, each whole.
    static func column(_ column: MediaDetailViewModel.Column) -> Self {
        MediaDetailPanel(title: column.title, facts: column.facts)
    }
}
