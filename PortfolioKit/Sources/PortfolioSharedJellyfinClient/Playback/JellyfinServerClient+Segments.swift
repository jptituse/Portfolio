import Foundation
import JellyfinAPI
import PortfolioShared

extension JellyfinServerClient {
    /// The parts of `item` its server has marked, such as its intro, in the order they play. Jellyfin
    /// lists them from 10.10 on (`/MediaSegments/{itemId}`), as Intro Skipper and other segment
    /// providers fill them in; an Outro is the credits.
    ///
    /// Only the kinds the app knows are asked for, so a kind a later server adds can't fail the rest:
    /// the SDK's types take no value they don't know.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server no longer accepts the session,
    ///   `.unreachable` or `.serverError`; `CancellationError` if the task is cancelled.
    public func segments(of item: MediaItem, session: UserSession) async throws -> [MediaSegment] {
        let result = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.getItemSegments(itemID: item.id, includeSegmentTypes: Self.segmentTypes)).value
        }
        return (result.items ?? []).compactMap(MediaSegment.init).sorted { $0.start < $1.start }
    }

    /// The kinds of segment Jellyfin marks that the app knows, all but Unknown.
    static let segmentTypes: [MediaSegmentType] = [.intro, .recap, .preview, .commercial, .outro]
}

extension MediaSegment {
    /// `dto` as a segment, or nil if it has no kind the app knows, or doesn't say where it starts and
    /// ends, or ends before it starts.
    init?(_ dto: MediaSegmentDto) {
        guard let type = dto.type, let kind = MediaSegmentKind(type),
            let start = dto.startTicks, let end = dto.endTicks, end > start else {
            return nil
        }
        self.init(kind: kind, start: Duration(ticks: start), end: Duration(ticks: end))
    }
}

extension MediaSegmentKind {
    /// Jellyfin's `type`: an Outro is the credits. Unknown is nil.
    init?(_ type: MediaSegmentType) {
        switch type {
        case .intro: self = .intro
        case .recap: self = .recap
        case .preview: self = .preview
        case .commercial: self = .commercial
        case .outro: self = .credits
        case .unknown: return nil
        }
    }
}
