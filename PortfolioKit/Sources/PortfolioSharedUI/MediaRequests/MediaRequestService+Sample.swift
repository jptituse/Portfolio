#if DEBUG
import Foundation
import PortfolioShared
import PortfolioSharedSeerrClient

extension MediaRequestsViewModel {
    /// Requests for previews, and for UI tests without a Seerr: the profile can manage them, and
    /// approving and declining them changes them here alone. A few movies and shows are pending, one is
    /// approved and one declined, asked for by people a day apart, with no artwork.
    public static func sample(serverName: String = "Preview Server") -> MediaRequestsViewModel {
        MediaRequestsViewModel(service: .sample(), serverName: serverName)
    }
}

extension MediaRequestService {
    @MainActor
    static func sample() -> MediaRequestService {
        let store = SampleRequests()
        return MediaRequestService(
            signIn: { "sample" },
            canManageRequests: { true },
            requests: { status, start, limit in
                let matching = store.requests.filter { status == nil || $0.status == status }
                let page = Array(matching.dropFirst(start).prefix(limit))
                return (page, start + page.count < matching.count ? start + page.count : nil)
            },
            status: { request in store.status(of: request.id) },
            approve: { request in store.decide(request.id, .approved) },
            decline: { request in store.decide(request.id, .declined) },
            choices: { request in
                MediaRequestChoices(offer: request.isShow ? .sampleShows : .sample, isAnime: false)
            },
            // Seerr made believe: where it goes changes in the app alone, as approving does.
            edit: { request, options in store.edit(request.id, options) },
            // Its page, with what the sample says of it: the sample session has no Seerr to describe it.
            makePage: { card in
                MediaDetailViewModel(card: card, loadDetails: { MediaItemDetails(credits: [
                    Credit(personID: "sample-request-director", name: "Sample Director", kind: .director),
                    Credit(personID: "sample-request-actor", name: "Sample Actor", kind: .actor, role: "Sample Role"),
                ]) })
            },
            images: SeerrImageResolver()
        )
    }
}

/// The sample's requests, which approving and declining change.
@MainActor
private final class SampleRequests {
    private(set) var requests: [MediaRequest]

    init() {
        let names = ["Alex", "Sam", "Jordan", "Riley"]
        let titles: [(name: String, kind: MediaItem.Kind, seasons: [Int], status: MediaRequest.Status)] = [
            ("Sample Requested Movie 1", .movie, [], .requested),
            ("Sample Requested Show 1", .series, [1, 2], .requested),
            ("Sample Requested Movie 2", .movie, [], .requested),
            ("Sample Requested Show 2", .series, [3], .requested),
            ("Sample Approved Movie", .movie, [], .approved),
            ("Sample Declined Movie", .movie, [], .declined),
        ]
        let now = Date.now
        requests = titles.enumerated().map { index, title in
            MediaRequest(
                id: String(index + 1),
                status: title.status,
                item: MediaItem(id: "sample-request-item-\(index + 1)", name: title.name, kind: title.kind, overview: "Asked for in Seerr.", productionYear: 2024, isOnServer: false),
                requestedBy: names[index % names.count],
                requestedAt: now.addingTimeInterval(-Double(index + 1) * 24 * 60 * 60),
                seasons: title.seasons,
                // The first asks for a quality profile and folder of its own; the rest, the defaults.
                decidedBy: title.status == .approved || title.status == .declined ? "Sam" : nil,
                destination: index == 0 ? MediaRequest.Destination(serverID: 0, qualityProfileID: 5, rootFolder: "/movies-kids") : MediaRequest.Destination()
            )
        }
    }

    func status(of id: MediaRequest.ID) -> MediaRequest.Status {
        requests.first { $0.id == id }?.status ?? .notRequested
    }

    /// Changes where a pending request goes once approved; one that isn't pending stays as it is.
    func edit(_ id: MediaRequest.ID, _ options: MovieRequestOptions) -> Bool {
        guard let index = requests.firstIndex(where: { $0.id == id }), requests[index].status == .requested else { return false }
        let destination = MediaRequest.Destination(
            serverID: options.serverID,
            qualityProfileID: options.profileID,
            rootFolder: options.rootFolder,
            languageProfileID: options.languageProfileID,
            tags: requests[index].destination.tags
        )
        requests[index] = requests[index].with(destination: destination)
        return true
    }

    /// Approves or declines a pending request; one that isn't pending stays as it is.
    func decide(_ id: MediaRequest.ID, _ status: MediaRequest.Status) -> MediaRequest.Status {
        guard let index = requests.firstIndex(where: { $0.id == id }) else { return .notRequested }
        if requests[index].status == .requested { requests[index] = requests[index].with(status: status) }
        return requests[index].status
    }
}
#endif
