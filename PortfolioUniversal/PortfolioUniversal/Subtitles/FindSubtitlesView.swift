import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Find Subtitles, or Report Subtitles (#75), on an iPhone, iPad or Mac: a sheet from the player's
/// Subtitles › Language and from the item's page, since the system's menus can't fill in as the server
/// answers. Its languages, those the profile would want first, filtered as they're typed, each open what
/// the server's providers find in it (`FoundSubtitlesView`), where each is downloaded at a touch, the
/// player playing it once the server lists it; or each reports in place, through Seerr.
struct FindSubtitlesView: View {
    let search: SubtitleSearchViewModel
    /// Over the player: half the screen's height on iPhone and iPad, so playback shows above it, and
    /// closing once subtitles downloaded are added, as they start showing (mine).
    var isOverPlayer = false

    @State private var filter = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let suggested = matching(search.suggestedLanguages)
                if !suggested.isEmpty {
                    Section("Suggested") { rows(suggested) }
                }
                Section("All Languages") { rows(matching(search.otherLanguages)) }
            }
            .navigationTitle(search.title ?? String(localized: "Subtitles"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .searchable(text: $filter, prompt: "Languages")
            .navigationDestination(for: Language.self) { language in
                FoundSubtitlesView(search: search, language: language)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: Metrics.width, idealWidth: Metrics.width, minHeight: Metrics.height, idealHeight: Metrics.height)
        #else
        .presentationDetents(isOverPlayer ? [.medium, .large] : [.large])
        #endif
        .onChange(of: addedCount) { added, adding in
            if isOverPlayer && adding > added { dismiss() }
        }
        .accessibilityIdentifier("subtitles.sheet")
    }

    /// How many it has downloaded and found listed.
    private var addedCount: Int {
        search.downloads.values.count { $0 == .added }
    }

    /// Those of `languages` whose names have what's typed.
    private func matching(_ languages: [Language]) -> [Language] {
        let filter = filter.trimmingCharacters(in: .whitespaces)
        guard !filter.isEmpty else { return languages }
        return languages.filter { $0.name.localizedStandardContains(filter) }
    }

    @ViewBuilder private func rows(_ languages: [Language]) -> some View {
        ForEach(languages) { language in
            switch search.offer {
            case .report:
                reportRow(language)
            case .find, nil:
                NavigationLink(value: language) {
                    LabeledContent(language.name) {
                        if let detail = search.searchDetail(in: language) { Text(detail) }
                    }
                }
            }
        }
    }

    /// A language to report the subtitles in, which says how that's going: reported until it's marked
    /// fixed, when it can be reported again.
    private func reportRow(_ language: Language) -> some View {
        let report = search.reportStatus(in: language)
        return Button {
            search.report(in: language)
        } label: {
            HStack {
                VStack(alignment: .leading) {
                    Text(language.name)
                        .foregroundStyle(.primary)
                    if case .failed(let message) = report {
                        Text(message)
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                    } else if report == .fixed {
                        Text("Marked fixed")
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                switch report {
                case .reporting: ProgressView()
                case .reported: Image(systemName: "checkmark").foregroundStyle(.tint)
                case .fixed, .failed, nil: EmptyView()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(report == .reporting || report == .reported)
        .accessibilityValue(search.reportDetail(in: language) ?? "")
    }

    struct Metrics {
        /// On a Mac, where a sheet is as big as it asks.
        static let width: CGFloat = 480
        static let height: CGFloat = 560
    }
}

/// What the server's providers find in one language, those matching the item's file first, each
/// downloaded at a touch, saying how that's going under its name.
struct FoundSubtitlesView: View {
    let search: SubtitleSearchViewModel
    let language: Language

    var body: some View {
        List {
            if case .found(let found) = search.searches[language.id] {
                ForEach(found) { subtitle in
                    row(subtitle)
                }
            }
        }
        .overlay {
            switch search.searches[language.id] {
            case .searching, nil:
                ProgressView("Searching…")
            case .found(let found) where found.isEmpty:
                ContentUnavailableView("Nothing Found", systemImage: "captions.bubble", description: Text("No subtitles in \(language.name) were found for \(search.item.name)."))
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Search", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { search.search(in: language) }
                }
            case .found:
                EmptyView()
            }
        }
        .navigationTitle(language.name)
        .onAppear { search.open(language) }
    }

    private func row(_ subtitle: FoundSubtitle) -> some View {
        let download = search.downloads[subtitle.id]
        return Button {
            search.download(subtitle)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: Metrics.spacing) {
                    Text(subtitle.name)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(search.downloadDetail(of: subtitle))
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                switch download {
                case .downloading: ProgressView()
                case .added: Image(systemName: "checkmark").foregroundStyle(.tint)
                case .failed, nil: EmptyView()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(download == .downloading || download == .added)
    }

    struct Metrics {
        static let spacing: CGFloat = 2
    }
}
