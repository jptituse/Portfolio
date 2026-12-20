import SwiftUI

/// The names Search suggests to finish what's typed, as rows right under the field, over its filters and
/// what it has found, scrolling with them, so what it finds shows as it's typed (the owner's ask: "Search needs to be live so
/// we shouldn't show the suggestion table like that. We should have the suggestion rows bellow the
/// searchfield but the rest of the results should be bellow the suggestions"): the system's own
/// (`searchSuggestions`) took the page's place on an iPad while the field had focus, covering what was
/// found. Each is a row as the system draws a suggestion, a magnifying glass before its name, and
/// choosing one searches it.
struct SearchSuggestionsView: View {
    let suggestions: [String]
    let choose: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(suggestions, id: \.self) { suggestion in
                Button {
                    choose(suggestion)
                } label: {
                    HStack(spacing: Metrics.iconSpacing) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.secondary)
                            .frame(width: Metrics.iconWidth)
                        Text(suggestion)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .font(.app(.body))
                    .padding(.vertical, Metrics.rowPadding)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                #if os(iOS)
                .hoverEffect(.highlight)
                #endif
                .accessibilityLabel(suggestion)
                .accessibilityHint("Searches for it")
                if suggestion != suggestions.last {
                    Divider()
                        .padding(.leading, Metrics.iconWidth + Metrics.iconSpacing)
                }
            }
        }
        .padding(.horizontal, Metrics.margin)
        .padding(.top, Metrics.topPadding)
    }
}

extension SearchSuggestionsView {
    /// Mine.
    struct Metrics {
        /// As the results', so the rows line up with the grid under them.
        static let margin = SearchResultsView.Metrics.margin
        static let iconWidth: CGFloat = 24
        static let iconSpacing: CGFloat = 12
        static let rowPadding: CGFloat = 11
        static let topPadding: CGFloat = 4
        /// How many show, so what's found still shows above an iPhone's keyboard.
        static let count = 4
    }
}
