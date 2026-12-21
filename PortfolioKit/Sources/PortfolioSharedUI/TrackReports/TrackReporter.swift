import Foundation
import Observation
import PortfolioShared

/// Where reporting a title's audio or subtitles in a language has got to, as its row says.
public enum TrackReportState: Hashable, Sendable {
    /// On its way to Seerr.
    case reporting
    /// Reported, and not fixed yet: it isn't reported again.
    case reported
    /// Reported, and marked fixed since: it can be reported again.
    case fixed
    case failed(String)
}

/// Reporting one title's audio or subtitles missing or wrong, in any of its languages, through the
/// profile's reports (`TrackReports`), which keep each report and follow it: what the subtitle search's
/// and the audio report's rows do.
@MainActor
@Observable
final class TrackReporter {
    let item: MediaItem
    let kind: TrackReport.Kind
    @ObservationIgnored let reports: TrackReports
    /// Reports on their way, and those that failed, by language.
    private var inFlight: [Language.ID: TrackReportState] = [:]
    @ObservationIgnored private var tasks: [Language.ID: Task<Void, Never>] = [:]

    init(item: MediaItem, kind: TrackReport.Kind, reports: TrackReports) {
        self.item = item
        self.kind = kind
        self.reports = reports
    }

    isolated deinit {
        for task in tasks.values { task.cancel() }
    }

    /// Where reporting in `language` has got to: on its way or failed, else as the profile's reports keep
    /// it, else nil, never reported.
    func status(in language: Language) -> TrackReportState? {
        if let state = inFlight[language.id] { return state }
        return switch reports.report(of: item, kind, in: language.code)?.status {
        case .open: .reported
        case .resolved: .fixed
        case nil: nil
        }
    }

    /// Reports in `language` unless that's on its way, or reported and not fixed yet. One that failed is
    /// tried again.
    func report(in language: Language) {
        switch status(in: language) {
        case .reporting, .reported: return
        case .fixed, .failed, nil: break
        }
        inFlight[language.id] = .reporting
        tasks[language.id] = Task { [weak self, reports, item, kind] in
            do {
                try await reports.report(kind, of: item, in: language)
                self?.inFlight[language.id] = nil
            } catch is CancellationError {
                self?.inFlight[language.id] = nil
            } catch TrackReportError.unknownTitle {
                self?.inFlight[language.id] = .failed(String(localized: "Seerr doesn't know \(item.name) yet, so it can't be reported there."))
            } catch {
                let activity = switch kind {
                case .audio: "reporting the audio"
                case .subtitles: "reporting the subtitles"
                }
                self?.inFlight[language.id] = .failed(SeerrFailure.message(for: error, activity: activity))
            }
        }
    }

    /// How reporting in `language` is going, under its name.
    func detail(in language: Language) -> String? {
        switch status(in: language) {
        case .reporting: String(localized: "Reporting…")
        case .reported: String(localized: "Reported")
        case .fixed: String(localized: "Marked fixed")
        case .failed(let message): message
        case nil: nil
        }
    }

    /// A language's row in a menu of them: checked while it's reported and not fixed yet, saying how
    /// that's going, which reports in it.
    func row(for language: Language) -> PlayerMenu.Item {
        PlayerMenu.Item(id: language.id, title: language.name, detail: detail(in: language), kind: .toggle(isOn: status(in: language) == .reported)) { [weak self] in
            self?.report(in: language)
        }
    }

    /// Asks Seerr where this title's open reports have got to, so its rows say: as its menu is prepared.
    func refresh() {
        Task { [reports, item] in await reports.check(item) }
    }
}
