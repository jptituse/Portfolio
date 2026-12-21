import Foundation
import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient

/// Finding subtitles for one movie or episode on the server, as the player's Subtitles › Language and
/// its page offer it (#75): its languages, Settings' subtitle language first, what the server's
/// providers find in each, those matching its file first, and downloading one, which the server saves
/// beside the media and lists among its streams once it has looked at the item again. Or, for someone the
/// server doesn't let find them, reporting them missing or wrong in a language through Seerr, as an issue
/// for whoever runs it.
///
/// What it offers is found out as it's prepared (`prepare()`), so it offers nothing until then. Drawn as
/// the player's menus on a TV (`menu(inPlayer:)`, and as a panel of its own on the item's page, with
/// `openMenu`, `choose(_:)` and `back()`), and as a sheet on an iPhone, iPad or Mac, which reads its state.
@MainActor
@Observable
public final class SubtitleSearchViewModel {
    /// What the profile may do.
    public enum Offer: Hashable, Sendable {
        /// Have the server find subtitles and download them.
        case find
        /// Report them missing or wrong through Seerr.
        case report
    }

    /// A search in one language.
    public enum Search: Hashable, Sendable {
        case searching
        case found([FoundSubtitle])
        case failed(String)
    }

    /// Subtitles being downloaded.
    public enum Download: Hashable, Sendable {
        case downloading
        /// Listed among the version's streams.
        case added
        case failed(String)
    }

    /// A report, in one language.
    public enum Report: Hashable, Sendable {
        case reporting
        case reported
        case failed(String)
    }

    /// Subtitles downloaded and listed: the version's streams before and after, and theirs, for the
    /// player to play them from where playback is, its streams numbered anew.
    public struct Added: Sendable {
        public let versionID: String?
        public let before: VersionStreams
        public let after: VersionStreams
        public let stream: VersionStreams.Stream
    }

    public let item: MediaItem
    /// The version they're for, by its identifier: the one playing, which the player says once it knows,
    /// else the item's first.
    @ObservationIgnored public var versionID: String?
    /// What the profile may do, once that's found out.
    public private(set) var offer: Offer?
    /// The languages to choose from: those the profile would want first, then all of them, by name.
    public private(set) var suggestedLanguages: [Language] = []
    public private(set) var allLanguages: [Language] = []
    /// What's been found in each language, by its code.
    public private(set) var searches: [Language.ID: Search] = [:]
    /// What's become of each download.
    public private(set) var downloads: [FoundSubtitle.ID: Download] = [:]
    /// What's become of each report, by language.
    public private(set) var reports: [Language.ID: Report] = [:]
    /// The language whose results show: on a sheet, the one chosen.
    public private(set) var chosenLanguage: Language?
    /// Run as subtitles downloaded are listed, as the player plays them.
    @ObservationIgnored public var onAdded: ((Added) -> Void)?
    /// Run as a panel of it closes, on an item's page.
    @ObservationIgnored public var onClose: () -> Void = {}

    /// The panel's menus open, from the first: on an item's page.
    private var path: [PlayerMenu.ID] = []
    /// The item focus goes to in what's open.
    public private(set) var focusTarget: PlayerMenu.Item.ID?

    @ObservationIgnored private let finding: SubtitleFinding
    @ObservationIgnored private var preparing: Task<Void, Never>?
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    /// Where reports go in Seerr, found once.
    @ObservationIgnored private var reportTarget: SubtitleReportTarget?

    init(item: MediaItem, versionID: String?, finding: SubtitleFinding) {
        self.item = item
        self.versionID = versionID
        self.finding = finding
    }

    isolated deinit {
        preparing?.cancel()
        for task in tasks.values { task.cancel() }
    }

    /// Finds out what the profile may do, and the languages, once.
    public func prepare() async {
        if preparing == nil {
            preparing = Task { [weak self, finding, item] in
                let offer = await finding.offer(for: item)
                guard let self, let offer else { return }
                let languages = await finding.languages(for: item)
                guard !languages.all.isEmpty else { return }
                suggestedLanguages = languages.suggested
                allLanguages = languages.all
                self.offer = offer
            }
        }
        await preparing?.value
    }

    /// Whether anything's offered.
    public var isOffered: Bool { offer != nil }

    /// The languages, without those suggested.
    public var otherLanguages: [Language] {
        allLanguages.filter { !suggestedLanguages.contains($0) }
    }

    // MARK: Finding

    /// Shows what's found in `language`, searching for it unless that's under way or done: a search that
    /// failed is tried again.
    public func open(_ language: Language) {
        chosenLanguage = language
        search(in: language)
    }

    /// Searches in `language` unless that's under way or done, or failed, when it's tried again.
    public func search(in language: Language) {
        guard offer == .find else { return }
        switch searches[language.id] {
        case .searching, .found: return
        case .failed, nil: break
        }
        searches[language.id] = .searching
        let versionID = versionID
        tasks["search.\(language.id)"] = Task { [weak self, finding, item] in
            do {
                let found = try await finding.search(for: item, version: versionID, in: language.code)
                self?.searches[language.id] = .found(found)
            } catch is CancellationError {
                self?.searches[language.id] = nil
            } catch {
                self?.searches[language.id] = .failed(LoadingFailure.message(for: error, server: finding.serverName(of: item), activity: "finding subtitles"))
            }
        }
    }

    /// Has the server download `subtitle`, unless it's on its way or there, and once the server lists
    /// it among the version's streams, says so (`onAdded`). The server answers before it has downloaded
    /// it, whether or not it could, and looks at the item again only after, so it's asked every
    /// `pollInterval` until it's listed, for at most `pollLimit`.
    public func download(_ subtitle: FoundSubtitle) {
        guard offer == .find else { return }
        switch downloads[subtitle.id] {
        case .downloading, .added: return
        case .failed, nil: break
        }
        downloads[subtitle.id] = .downloading
        let versionID = versionID
        tasks["download.\(subtitle.id)"] = Task { [weak self, finding, item] in
            do {
                let before = try await finding.streams(of: item, version: versionID)
                try await finding.download(subtitle.id, for: item, version: versionID)
                let deadline = ContinuousClock.now + finding.pollLimit
                while true {
                    let after = try await finding.streams(of: item, version: versionID)
                    let added = after.subtitleFilesAdded(since: before)
                    if let stream = added.first(where: { $0.language?.caseInsensitiveCompare(subtitle.language ?? "") == .orderedSame }) ?? added.last {
                        guard let self else { return }
                        downloads[subtitle.id] = .added
                        onAdded?(Added(versionID: versionID, before: before, after: after, stream: stream))
                        return
                    }
                    guard ContinuousClock.now < deadline, self != nil else { throw SubtitleSearchError.notListed }
                    try await Task.sleep(for: finding.pollInterval)
                }
            } catch is CancellationError {
                self?.downloads[subtitle.id] = nil
            } catch SubtitleSearchError.notListed {
                self?.downloads[subtitle.id] = .failed(String(localized: "\(finding.serverName(of: item)) couldn't download these subtitles."))
            } catch {
                self?.downloads[subtitle.id] = .failed(LoadingFailure.message(for: error, server: finding.serverName(of: item), activity: "downloading subtitles"))
            }
        }
    }

    // MARK: Reporting

    /// Reports the subtitles in `language` missing or wrong through Seerr, unless that's under way or
    /// done. One that failed is tried again.
    public func report(in language: Language) {
        guard offer == .report else { return }
        switch reports[language.id] {
        case .reporting, .reported: return
        case .failed, nil: break
        }
        reports[language.id] = .reporting
        let requests = finding.movieRequests
        tasks["report.\(language.id)"] = Task { [weak self, item] in
            do {
                let target: SubtitleReportTarget
                if let known = self?.reportTarget {
                    target = known
                } else {
                    guard let found = try await requests.subtitleReportTarget(for: item) else {
                        self?.reports[language.id] = .failed(String(localized: "Seerr doesn't know \(item.name) yet, so it can't be reported there."))
                        return
                    }
                    self?.reportTarget = found
                    target = found
                }
                try await requests.reportSubtitles(of: target, in: language.name)
                self?.reports[language.id] = .reported
            } catch is CancellationError {
                self?.reports[language.id] = nil
            } catch {
                self?.reports[language.id] = .failed(SeerrFailure.message(for: error, activity: "reporting the subtitles"))
            }
        }
    }

    // MARK: Menus

    /// The menu's identifier.
    nonisolated static let menuID = "subtitles.find"

    /// Find Subtitles, or Report Subtitles: the languages, those wanted first, each opening what's found
    /// in it, or reporting in it. In the player, choosing subtitles downloads them and closes the menus,
    /// as any choice there does, and they play once the server lists them; on the page, each is picked
    /// in place, the panel staying open. A report is in place either way. Nil until it's offered.
    public func menu(inPlayer: Bool) -> PlayerMenu? {
        guard let offer else { return nil }
        let title = Self.title(of: offer)
        func items(_ languages: [Language]) -> [PlayerMenu.Item] {
            languages.map { language in
                switch offer {
                case .find:
                    PlayerMenu.Item(id: language.id, title: language.name, detail: searchDetail(in: language), kind: .submenu(resultsMenu(in: language, inPlayer: inPlayer))) { [weak self] in
                        self?.search(in: language)
                    }
                case .report:
                    PlayerMenu.Item(id: language.id, title: language.name, detail: reportDetail(in: language), kind: .toggle(isOn: reports[language.id] == .reported)) { [weak self] in
                        self?.report(in: language)
                    }
                }
            }
        }
        var sections = [PlayerMenu.Section(id: "suggested", header: offer == .find ? String(localized: "Find in") : String(localized: "Report"), items: items(suggestedLanguages))]
        if !otherLanguages.isEmpty {
            sections.append(PlayerMenu.Section(id: "all", header: String(localized: "All Languages"), items: items(otherLanguages)))
        }
        return PlayerMenu(id: Self.menuID, title: title, sections: sections)
    }

    /// "Find Subtitles", or "Report Subtitles", as what's offered opens.
    public var title: String? {
        offer.map(Self.title(of:))
    }

    nonisolated static func title(of offer: Offer) -> String {
        switch offer {
        case .find: String(localized: "Find Subtitles")
        case .report: String(localized: "Report Subtitles")
        }
    }

    /// What's been found in `language`, as a submenu: each with what it is, or while searching, nothing
    /// found or failing, a row saying so, which tries again after a failure.
    private func resultsMenu(in language: Language, inPlayer: Bool) -> PlayerMenu {
        let items: [PlayerMenu.Item] = switch searches[language.id] {
        case .found(let found) where !found.isEmpty:
            found.map { subtitle in
                let isAdded = downloads[subtitle.id] == .added
                return PlayerMenu.Item(
                    id: subtitle.id,
                    title: subtitle.name,
                    detail: downloadDetail(of: subtitle),
                    kind: inPlayer ? .choice(isChosen: isAdded) : .toggle(isOn: isAdded)
                ) { [weak self] in
                    self?.download(subtitle)
                }
            }
        case .found:
            [Self.status(String(localized: "Nothing Found"))]
        case .failed(let message):
            [PlayerMenu.Item(id: Self.statusID, title: String(localized: "Try Again"), detail: message, kind: .toggle(isOn: false)) { [weak self] in
                self?.search(in: language)
            }]
        case .searching, nil:
            [Self.status(String(localized: "Searching…"))]
        }
        return PlayerMenu(id: "\(Self.menuID).\(language.id)", title: language.name, sections: [
            PlayerMenu.Section(id: "found", header: language.name, items: items),
        ])
    }

    /// A row that says how a search is going, and does nothing: a status row that can't take focus would
    /// leave a menu of nothing else with focus nowhere.
    private static func status(_ title: String) -> PlayerMenu.Item {
        PlayerMenu.Item(id: statusID, title: title, kind: .toggle(isOn: false))
    }

    nonisolated static let statusID = "status"

    /// How finding subtitles in `language` is going, under its name.
    public func searchDetail(in language: Language) -> String? {
        switch searches[language.id] {
        case .searching: String(localized: "Searching…")
        case .found(let found):
            if found.contains(where: { downloads[$0.id] == .downloading }) {
                String(localized: "Downloading…")
            } else if found.contains(where: { downloads[$0.id] == .added }) {
                String(localized: "Added")
            } else if found.isEmpty {
                String(localized: "Nothing found")
            } else {
                found.count == 1 ? String(localized: "1 found") : String(localized: "\(found.count) found")
            }
        case .failed: String(localized: "Couldn't search")
        case nil: nil
        }
    }

    /// What `subtitle` is, or how its download is going.
    public func downloadDetail(of subtitle: FoundSubtitle) -> String {
        switch downloads[subtitle.id] {
        case .downloading: String(localized: "Downloading…")
        case .added: String(localized: "Added")
        case .failed(let message): message
        case nil: Self.description(of: subtitle)
        }
    }

    /// How reporting in `language` is going, under its name.
    public func reportDetail(in language: Language) -> String? {
        switch reports[language.id] {
        case .reporting: String(localized: "Reporting…")
        case .reported: String(localized: "Reported")
        case .failed(let message): message
        case nil: nil
        }
    }

    /// What subtitles are, in a line: whether they match the file, their format, what they're for, how
    /// they're rated and how many have downloaded them, and where they're from (mine).
    public nonisolated static func description(of subtitle: FoundSubtitle) -> String {
        var parts: [String] = []
        if subtitle.matchesFile { parts.append(String(localized: "Matches this file")) }
        if let format = subtitle.format, !format.isEmpty { parts.append(format.uppercased()) }
        if subtitle.isHearingImpaired { parts.append("SDH") }
        if subtitle.isForced { parts.append(String(localized: "Forced")) }
        if subtitle.isMachineTranslated { parts.append(String(localized: "Machine translated")) }
        if let rating = subtitle.rating, rating > 0 { parts.append("★ \(rating.formatted(.number.precision(.fractionLength(0...1))))") }
        if let downloads = subtitle.downloads, downloads > 0 {
            parts.append(String(localized: "\(downloads.formatted(.number.notation(.compactName))) downloads"))
        }
        if let provider = subtitle.provider, !provider.isEmpty { parts.append(provider) }
        return parts.joined(separator: " · ")
    }

    // MARK: A panel of its own

    /// The panel's menu, or the language open in its place: on an item's page.
    public var openMenu: PlayerMenu? {
        guard let root = menu(inPlayer: false) else { return nil }
        guard let opened = path.last else { return root }
        return root.sections.flatMap(\.items).compactMap(\.submenu).first { $0.id == opened } ?? root
    }

    /// 1 for the languages, 2 for what's found in one.
    public var depth: Int {
        path.isEmpty ? 1 : 2
    }

    /// Opens the panel on its first language.
    public func openPanel() {
        path = []
        focusTarget = menu(inPlayer: false)?.firstFocus(asSubmenu: false)
    }

    /// Select on a row: a language opens what's found in it, searching, or reports in it; subtitles are
    /// downloaded, and a status row tries again or does nothing, the panel staying open.
    public func choose(_ item: PlayerMenu.Item) {
        guard item.isEnabled else { return }
        if case .submenu(let opened) = item.kind {
            item.action()
            path = [opened.id]
            focusTarget = opened.firstFocus(asSubmenu: true)
        } else {
            item.action()
            focusTarget = item.id
        }
    }

    /// Menu: back to the languages, on the one opened, else closes the panel.
    public func back() {
        if let closing = path.popLast() {
            focusTarget = menu(inPlayer: false)?.sections.flatMap(\.items).first { $0.submenu?.id == closing }?.id
        } else {
            onClose()
        }
    }
}

enum SubtitleSearchError: Error {
    /// The server didn't list subtitles downloaded in time.
    case notListed
}
