#if os(macOS)
import SwiftUI

/// The names Search suggests on a Mac, in a glass panel just under the toolbar's field, over what's
/// found rather than pushing it down, as a Mac's search field draws its menu (the owner's ask: "make
/// the mac search bar also overlay instead of pushing all the content"): the field's own menu
/// (`searchSuggestions`) showed nothing (the owner found it). The row under the pointer is lit in the
/// accent color, as a menu's is, and choosing one searches it. Its look and size are mine.
struct SearchSuggestionsMenuView: View {
    let suggestions: [String]
    let choose: (String) -> Void

    /// The suggestion under the pointer.
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions, id: \.self) { suggestion in
                row(suggestion)
            }
        }
        .padding(Metrics.panelPadding)
        .frame(maxWidth: Metrics.width)
        .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        .padding(.horizontal, Metrics.margin)
        .padding(.top, Metrics.topPadding)
    }

    private func row(_ suggestion: String) -> some View {
        let isLit = hovered == suggestion
        return Button {
            choose(suggestion)
        } label: {
            HStack(spacing: Metrics.iconSpacing) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(isLit ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
                    .frame(width: Metrics.iconWidth)
                Text(suggestion)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.app(.body))
            .foregroundStyle(isLit ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.primary))
            .padding(.horizontal, Metrics.rowInset)
            .padding(.vertical, Metrics.rowPadding)
            .background { highlight(isLit) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isOver in
            if isOver {
                hovered = suggestion
            } else if hovered == suggestion {
                hovered = nil
            }
        }
        .accessibilityLabel(suggestion)
        .accessibilityHint("Searches for it")
    }

    @ViewBuilder private func highlight(_ isLit: Bool) -> some View {
        if isLit {
            RoundedRectangle(cornerRadius: Metrics.rowCornerRadius, style: .continuous)
                .fill(Color.accentColor)
        }
    }
}

extension SearchSuggestionsMenuView {
    /// Mine.
    struct Metrics {
        /// About as wide as the toolbar's field it hangs under.
        static let width: CGFloat = 460
        static let cornerRadius: CGFloat = 16
        static let panelPadding: CGFloat = 6
        static let rowInset: CGFloat = 10
        static let rowPadding: CGFloat = 7
        static let rowCornerRadius: CGFloat = 10
        static let iconWidth: CGFloat = 20
        static let iconSpacing: CGFloat = 10
        /// Room between the toolbar and the panel.
        static let topPadding: CGFloat = 6
        /// From the window's edges, in a narrow window.
        static let margin: CGFloat = 16
        /// How many show: more than on an iPhone, with no keyboard to leave room for.
        static let count = 6
    }
}
#endif
