import Foundation
import Observation
import PortfolioShared

/// Reporting a movie's or an episode's audio missing or wrong in a language through Seerr, as an issue for
/// whoever runs it, as the player's Audio menu offers it: its server's languages, Settings' audio language
/// first, each reporting in it, saying once it's reported and once it's marked fixed (`TrackReports`).
///
/// What it offers is found out as it's prepared (`prepare()`), so it offers nothing until then: anyone
/// with Seerr available and Create Issues or Manage Issues there, for a title on the server it goes with.
@MainActor
@Observable
public final class AudioReportViewModel {
    public let item: MediaItem
    /// Whether the profile may report it, once that's found out.
    public private(set) var isOffered = false
    /// The languages to choose from: those the profile would want first, then all of them, by name.
    public private(set) var suggestedLanguages: [Language] = []
    public private(set) var allLanguages: [Language] = []

    @ObservationIgnored private let finding: SubtitleFinding
    private let reporter: TrackReporter
    @ObservationIgnored private var preparing: Task<Void, Never>?

    init(item: MediaItem, finding: SubtitleFinding) {
        self.item = item
        self.finding = finding
        reporter = TrackReporter(item: item, kind: .audio, reports: finding.reports)
    }

    isolated deinit {
        preparing?.cancel()
    }

    /// Finds out whether the profile may report it, and the languages, once, and asks where its reports
    /// have got to.
    public func prepare() async {
        if preparing == nil {
            preparing = Task { [weak self, finding, item] in
                guard await finding.canReport(item) else { return }
                let languages = await finding.languages(for: item, of: .audio)
                guard let self, !languages.all.isEmpty else { return }
                suggestedLanguages = languages.suggested
                allLanguages = languages.all
                isOffered = true
                reporter.refresh()
            }
        }
        await preparing?.value
    }

    /// The languages, without those suggested.
    public var otherLanguages: [Language] {
        allLanguages.filter { !suggestedLanguages.contains($0) }
    }

    /// Reports the audio in `language` missing or wrong, unless that's on its way, or reported and not
    /// fixed yet.
    public func report(in language: Language) {
        guard isOffered else { return }
        reporter.report(in: language)
    }

    /// Where reporting in `language` has got to.
    public func status(in language: Language) -> TrackReportState? {
        reporter.status(in: language)
    }

    /// How reporting in `language` is going, under its name.
    public func detail(in language: Language) -> String? {
        reporter.detail(in: language)
    }

    /// The menu's identifier.
    nonisolated static let menuID = "audio.report"

    /// Report Audio: the languages, those wanted first, each reporting in it in place. Nil until it's
    /// offered.
    public func menu() -> PlayerMenu? {
        guard isOffered else { return nil }
        var sections = [PlayerMenu.Section(id: "suggested", header: String(localized: "Report"), items: suggestedLanguages.map(reporter.row(for:)))]
        if !otherLanguages.isEmpty {
            sections.append(PlayerMenu.Section(id: "all", header: String(localized: "All Languages"), items: otherLanguages.map(reporter.row(for:))))
        }
        return PlayerMenu(id: Self.menuID, title: String(localized: "Report Audio"), sections: sections)
    }
}
