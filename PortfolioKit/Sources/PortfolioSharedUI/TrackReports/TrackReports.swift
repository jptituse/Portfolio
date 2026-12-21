import Foundation
import Observation
import PortfolioShared
import SwiftUI

/// The open profile's reports of titles' audio and subtitles missing or wrong, made from here through
/// Seerr as issues for whoever runs it, followed until someone marks each fixed, when a notice says so.
///
/// Seerr keeps no language for an issue, only the words of its first comment, so each report made here is
/// kept on this device, in the profile's preferences (`ProfilePreferences.trackReports`), with its issue's
/// number, title, kind and language. Where each has got to is asked of Seerr (`GET /issue/{id}`): as the
/// main UI opens (`start()`), every `checkInterval` meanwhile, as the app comes back from the background,
/// and as a title's report menu is prepared, only while any is open. One Seerr no longer has, as when
/// someone deleted it, is forgotten; one marked fixed is kept for `keptAfterResolving`, saying so in its
/// language's row, then forgotten, and can be reported again meanwhile.
@MainActor
@Observable
public final class TrackReports {
    @ObservationIgnored private let preferences: ProfilePreferences?
    @ObservationIgnored let movieRequests: MovieRequests
    /// Shows a notice, its header over its text, such as `RemoteControlViewModel.showNotice`.
    @ObservationIgnored var onNotice: @MainActor (_ header: String, _ text: String) -> Void = { _, _ in }
    @ObservationIgnored private let checkInterval: Duration
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var following: Task<Void, Never>?
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var backgroundReturn = BackgroundReturn()
    /// Where each title's reports go in Seerr, found once.
    @ObservationIgnored private var targets: [MediaItem.Key: TrackReportTarget] = [:]

    /// How often open reports are asked about while the main UI is open: mine.
    public nonisolated static let checkInterval = Duration.seconds(15 * 60)
    /// How long a report marked fixed is kept, its row saying so: mine.
    public nonisolated static let keptAfterResolving: TimeInterval = 30 * 24 * 60 * 60

    /// - Parameter now: today, as reports are dated.
    init(
        preferences: ProfilePreferences?,
        movieRequests: MovieRequests,
        checkInterval: Duration = TrackReports.checkInterval,
        now: @escaping @MainActor () -> Date = { Date() }
    ) {
        self.preferences = preferences
        self.movieRequests = movieRequests
        self.checkInterval = checkInterval
        self.now = now
        reports = preferences?.trackReports ?? []
    }

    isolated deinit {
        following?.cancel()
        checking?.cancel()
    }

    /// Every report made here that's kept, oldest first: in the profile's preferences, so they outlast the
    /// app.
    public private(set) var reports: [TrackReport] {
        didSet { if reports != oldValue { preferences?.trackReports = reports } }
    }

    /// The latest report of `item`'s `kind` in `language`, an ISO 639-2 code, if it's kept.
    public func report(of item: MediaItem, _ kind: TrackReport.Kind, in language: String) -> TrackReport? {
        reports.last { $0.item == item.key && $0.kind == kind && $0.language.caseInsensitiveCompare(language) == .orderedSame }
    }

    /// Whether `item`'s `kind` in `language` has been reported and isn't fixed yet, so isn't reported
    /// again.
    public func isOpen(_ item: MediaItem, _ kind: TrackReport.Kind, in language: String) -> Bool {
        report(of: item, kind, in: language)?.status == .open
    }

    /// Reports `item`'s `kind` in `language` missing or wrong through Seerr, and keeps the report to
    /// follow it.
    ///
    /// - Throws: `TrackReportError.unknownTitle` where Seerr has no record of the title, and as Seerr's
    ///   client does.
    func report(_ kind: TrackReport.Kind, of item: MediaItem, in language: Language) async throws {
        let target: TrackReportTarget
        if let known = targets[item.key] {
            target = known
        } else {
            guard let found = try await movieRequests.reportTarget(for: item) else { throw TrackReportError.unknownTitle }
            targets[item.key] = found
            target = found
        }
        let issueID = try await movieRequests.report(kind, of: target, in: language.name)
        reports.append(TrackReport(
            issueID: issueID,
            item: item.key,
            title: Self.title(of: item),
            kind: kind,
            language: language.code,
            languageName: language.name,
            reportedAt: now()
        ))
    }

    /// What a report names `item` by: a movie's name, or an episode's show and number.
    static func title(of item: MediaItem) -> String {
        guard let episode = item.episode, let show = episode.seriesName, let number = episode.shortLabel else { return item.name }
        return "\(show) \(number)"
    }

    // MARK: Following

    /// Asks where the open reports have got to now, then every `checkInterval`, for as long as the profile
    /// is open: from the main UI as it appears. Once is enough.
    public func start() {
        guard following == nil else { return }
        let interval = checkInterval
        following = Task { [weak self] in
            while !Task.isCancelled {
                await self?.check()
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// Asks again as the app comes back from the background, which may be hours later.
    public func scenePhaseChanged(to phase: ScenePhase) {
        guard backgroundReturn.phaseChanged(to: phase) else { return }
        Task { await check() }
    }

    /// Asks Seerr where each open report has got to, `item`'s alone if given, one check at a time: one
    /// marked fixed is kept so, with a notice saying so, and one Seerr no longer has is forgotten. One
    /// Seerr couldn't say of stays as it was. Asks nothing while none is open or Seerr isn't available.
    func check(_ item: MediaItem? = nil) async {
        if let checking {
            await checking.value
            if item == nil { return }
        }
        let open = reports.filter { $0.status == .open && (item == nil || $0.item == item?.key) }
        forgetOldReports()
        guard !open.isEmpty, movieRequests.isAvailable else { return }
        let task = Task { [weak self, movieRequests] in
            // Asked all at once.
            let asks = open.map { report in (report.issueID, Task { try await movieRequests.issue(report.issueID) }) }
            var found: [Int: ReportedIssue?] = [:]
            for (id, ask) in asks {
                do {
                    found[id] = .some(try await ask.value)
                } catch {
                    // Seerr couldn't say: it stays as it was.
                }
            }
            self?.apply(found)
        }
        checking = task
        await task.value
        if checking == task { checking = nil }
    }

    /// Keeps what Seerr said of each report it said anything of, by issue: forgotten if it has none,
    /// marked fixed if it's resolved, and tells of those just fixed.
    private func apply(_ found: [Int: ReportedIssue?]) {
        guard !found.isEmpty else { return }
        var fixed: [(report: TrackReport, issue: ReportedIssue)] = []
        var reports = reports
        reports.removeAll { report in found[report.issueID].map { $0 == nil } ?? false }
        for index in reports.indices {
            guard reports[index].status == .open, let issue = found[reports[index].issueID] ?? nil, issue.isResolved else { continue }
            reports[index].status = .resolved
            reports[index].resolvedAt = now()
            fixed.append((reports[index], issue))
        }
        if reports != self.reports { self.reports = reports }
        if let notice = Self.notice(for: fixed) { onNotice(notice.header, notice.text) }
    }

    /// Forgets reports marked fixed more than `keptAfterResolving` ago.
    private func forgetOldReports() {
        let cutoff = now().addingTimeInterval(-Self.keptAfterResolving)
        let isOld = { (report: TrackReport) in report.status == .resolved && (report.resolvedAt ?? report.reportedAt) <= cutoff }
        if reports.contains(where: isOld) { reports.removeAll(where: isOld) }
    }

    // MARK: Notices

    /// What a notice says of reports just marked fixed: one by its language and title, with the reply
    /// that came with it, if any, or several in a list (the words mine). Nil for none.
    nonisolated static func notice(for fixed: [(report: TrackReport, issue: ReportedIssue)]) -> (header: String, text: String)? {
        guard let first = fixed.first else { return nil }
        guard fixed.count > 1 else {
            let report = first.report
            let header = switch report.kind {
            case .audio: String(localized: "Audio Fixed")
            case .subtitles: String(localized: "Subtitles Fixed")
            }
            var text = switch report.kind {
            case .audio: String(localized: "The \(report.languageName) audio of \(report.title) was marked fixed.")
            case .subtitles: String(localized: "The \(report.languageName) subtitles of \(report.title) were marked fixed.")
            }
            if let reply = first.issue.reply {
                text += "\n" + (reply.author.map { String(localized: "\($0): “\(reply.message)”") } ?? "“\(reply.message)”")
            }
            return (header, text)
        }
        let named = fixed.map { fixed in
            switch fixed.report.kind {
            case .audio: String(localized: "the \(fixed.report.languageName) audio of \(fixed.report.title)")
            case .subtitles: String(localized: "the \(fixed.report.languageName) subtitles of \(fixed.report.title)")
            }
        }
        return (String(localized: "Reports Fixed"), String(localized: "Marked fixed: \(named.formatted(.list(type: .and)))."))
    }
}

/// Why a report couldn't be made.
enum TrackReportError: Error {
    /// Seerr has no record of the title, which it keeps only for what's been asked for and what its scan
    /// of its media server has found there.
    case unknownTitle
}
