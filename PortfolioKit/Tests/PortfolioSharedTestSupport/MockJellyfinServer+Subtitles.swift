import Foundation
import Synchronization

/// Finding and downloading subtitles, as Jellyfin answers them (`SubtitleController` and
/// `SubtitleManager`, read from 12.4's source): only for an account with subtitle management
/// (`Account.managesSubtitles`), turning away anyone else with 403; a download answered with 204 whether
/// or not it worked, saved beside the media under a name of its own, numbered where one's there already,
/// and listed among the item's streams once the server has looked at the item again, files beside the
/// media first, so the streams after it move along.
extension MockJellyfinServer {
    /// Subtitles one of the server's providers finds.
    public struct RemoteSubtitle: Sendable {
        public var id: String
        public var name: String
        /// A three-letter code.
        public var language: String
        public var format: String
        public var provider: String
        public var isHashMatch: Bool
        public var isHearingImpaired: Bool
        public var downloadCount: Int?
        public var communityRating: Double?

        public init(
            id: String,
            name: String,
            language: String,
            format: String = "srt",
            provider: String = "Open Subtitles",
            isHashMatch: Bool = false,
            isHearingImpaired: Bool = false,
            downloadCount: Int? = nil,
            communityRating: Double? = nil
        ) {
            self.id = id
            self.name = name
            self.language = language
            self.format = format
            self.provider = provider
            self.isHashMatch = isHashMatch
            self.isHearingImpaired = isHearingImpaired
            self.downloadCount = downloadCount
            self.communityRating = communityRating
        }
    }

    struct SubtitleStore {
        var providers: [String] = []
        var found: [String: [RemoteSubtitle]] = [:]
        var downloads: [(item: String, subtitle: String)] = []
        var readsBeforeListing = 0
        var failsDownloads = false
        /// Downloads not listed yet, by item: each subtitles' stream to add, and how many more times the
        /// item is read before it is.
        var pending: [String: [(stream: Stream, readsLeft: Int)]] = [:]
    }

    /// The server's subtitle providers, as `/Libraries/AvailableOptions` lists them: none unless a test
    /// says, as a server without a subtitle plugin has.
    public var subtitleProviders: [String] {
        get { subtitleStore.withLock { $0.providers } }
        set { subtitleStore.withLock { $0.providers = newValue } }
    }

    /// What the providers find for each item, by its identifier, in every language: a search lists those
    /// in the language asked for.
    public var remoteSubtitles: [String: [RemoteSubtitle]] {
        get { subtitleStore.withLock { $0.found } }
        set { subtitleStore.withLock { $0.found = newValue } }
    }

    /// How many times an item is read (`/Items/{id}`) after a download before the server lists it, as
    /// its refresh takes a moment: none unless a test says.
    public var readsBeforeListingSubtitles: Int {
        get { subtitleStore.withLock { $0.readsBeforeListing } }
        set { subtitleStore.withLock { $0.readsBeforeListing = newValue } }
    }

    /// Whether downloads fail, as a provider can: still answered with 204, and never listed.
    public var failsSubtitleDownloads: Bool {
        get { subtitleStore.withLock { $0.failsDownloads } }
        set { subtitleStore.withLock { $0.failsDownloads = newValue } }
    }

    /// The subtitles downloaded, in order, each with the item it was for.
    public var downloadedSubtitles: [(item: String, subtitle: String)] {
        subtitleStore.withLock { $0.downloads }
    }

    func availableOptionsJSON() -> [String: Any] {
        [
            "MetadataSavers": [Any](), "MetadataReaders": [Any](), "SubtitleFetchers": subtitleProviders.map { ["Name": $0, "DefaultEnabled": true] },
            "LyricFetchers": [Any](), "MediaSegmentProviders": [Any](), "TypeOptions": [Any](),
        ]
    }

    func remoteSubtitlesResponse(_ method: String, _ path: String, _ request: URLRequest) -> Response {
        guard let account = account(for: request) else { return Response(status: 401) }
        guard account.managesSubtitles else { return Response(status: 403) }
        let parts = path.split(separator: "/").map(String.init)
        guard parts.count == 5, let item = items.first(where: { $0.id == parts[1] }) else { return Response(status: 404) }
        switch method {
        case "GET":
            let found = (remoteSubtitles[item.id] ?? []).filter { $0.language == parts[4] }
            return Response(status: 200, json: found.map { subtitle in
                var json: [String: Any] = [
                    "Id": subtitle.id, "Name": subtitle.name, "ThreeLetterISOLanguageName": subtitle.language,
                    "Format": subtitle.format, "ProviderName": subtitle.provider, "IsHashMatch": subtitle.isHashMatch,
                    "HearingImpaired": subtitle.isHearingImpaired, "Forced": false, "MachineTranslated": false, "AiTranslated": false,
                ]
                json["DownloadCount"] = subtitle.downloadCount
                json["CommunityRating"] = subtitle.communityRating
                return json
            })
        case "POST":
            subtitleStore.withLock { $0.downloads.append((item.id, parts[4])) }
            guard !failsSubtitleDownloads, let subtitle = remoteSubtitles[item.id]?.first(where: { $0.id == parts[4] }) else {
                // Jellyfin only logs why.
                return Response(status: 204)
            }
            let stream = downloadedStream(subtitle, for: item)
            subtitleStore.withLock { $0.pending[item.id, default: []].append((stream, $0.readsBeforeListing)) }
            listDownloadedSubtitles(of: item.id, reading: false)
            return Response(status: 204)
        default:
            return Response(status: 404)
        }
    }

    /// Lists what's been downloaded for `itemID` once it has been read as many times since as the server
    /// takes, as it's downloaded or read: each counts down a read that doesn't see it yet.
    func listDownloadedSubtitles(of itemID: String, reading: Bool = true) {
        let due = subtitleStore.withLock { store -> [Stream] in
            guard let pending = store.pending[itemID] else { return [] }
            store.pending[itemID] = pending.filter { $0.readsLeft > 0 }.map { ($0.stream, reading ? $0.readsLeft - 1 : $0.readsLeft) }
            return pending.filter { $0.readsLeft == 0 }.map(\.stream)
        }
        for stream in due { add(stream, to: itemID) }
    }

    /// The subtitles' file, named as Jellyfin names it beside the media: the language, then `.sdh`, then
    /// a number where that name's taken.
    private func downloadedStream(_ subtitle: RemoteSubtitle, for item: Item) -> Stream {
        let base = "/media/Film/Film.\(subtitle.language)\(subtitle.isHearingImpaired ? ".sdh" : "")"
        let taken = Set(item.streams.compactMap(\.path) + subtitleStore.withLock { $0.pending[item.id, default: []].compactMap(\.stream.path) })
        var path = "\(base).\(subtitle.format)"
        var counter = 0
        while taken.contains(path) {
            path = "\(base).\(counter).\(subtitle.format)"
            counter += 1
        }
        return Stream(index: 0, kind: .subtitle, title: "\(subtitle.language) - \(subtitle.format.uppercased()) - External", language: subtitle.language, codec: subtitle.format, isExternal: true, path: path)
    }

    /// Adds `stream` after the item's other files beside it, moving the streams after it along.
    private func add(_ stream: Stream, to itemID: String) {
        var items = items
        guard let place = items.firstIndex(where: { $0.id == itemID }) else { return }
        var item = items[place]
        let index = item.streams.filter(\.isExternal).count
        func moved(_ number: Int?) -> Int? { number.map { $0 >= index ? $0 + 1 : $0 } }
        item.streams = item.streams.map { existing in
            var existing = existing
            if existing.index >= index { existing.index += 1 }
            return existing
        }
        var added = stream
        added.index = index
        item.streams.insert(added, at: item.streams.firstIndex { $0.index > index } ?? item.streams.endIndex)
        item.defaultAudioStream = moved(item.defaultAudioStream)
        item.defaultSubtitleStream = moved(item.defaultSubtitleStream)
        items[place] = item
        self.items = items
    }
}
