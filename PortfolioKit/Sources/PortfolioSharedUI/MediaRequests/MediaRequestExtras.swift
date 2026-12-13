import Foundation
import PortfolioShared

extension MediaRequest {
    /// Whether it asks for a show: Seerr asks for a show's seasons, a movie's none.
    var isShow: Bool {
        !seasons.isEmpty || item?.kind == .series
    }

    /// What it asks for, by name: "Unknown Title" where the request service couldn't say, as Seerr's own
    /// page has it.
    var title: String {
        guard let name = item?.name, !name.isEmpty else { return String(localized: "Unknown Title") }
        return name
    }

    /// What it asks for, as its card shows it, known by the request's own identifier: a title can be
    /// asked for more than once, such as one season of a show and then another, and each request has a
    /// poster and a card of its own. Without what the service said of it, it's a movie, or a show for
    /// seasons asked for, with only a name.
    var cardItem: MediaItem {
        MediaItem(
            id: "request-\(id)",
            name: title,
            kind: item?.kind ?? (seasons.isEmpty ? .movie : .series),
            overview: item?.overview,
            productionYear: item?.productionYear,
            runtime: item?.runtime,
            officialRating: item?.officialRating,
            communityRating: item?.communityRating,
            genres: item?.genres ?? [],
            images: item?.images ?? [:],
            primaryImageAspectRatio: item?.primaryImageAspectRatio,
            premiereDate: item?.premiereDate,
            tmdbID: item?.tmdbID,
            isOnServer: false
        )
    }

    /// The seasons asked for, with runs of them together: "Season 2", "Seasons 1–3 and 5". Nil for a
    /// movie.
    var seasonsLabel: String? {
        Self.seasonsLabel(seasons)
    }

    /// `seasons`, with runs of them together: "Season 2", "Seasons 1–3 and 5". Nil for none.
    static func seasonsLabel(_ seasons: [Int]) -> String? {
        guard !seasons.isEmpty else { return nil }
        var runs: [ClosedRange<Int>] = []
        for season in seasons.sorted() {
            if let last = runs.last, last.upperBound + 1 == season {
                runs[runs.count - 1] = last.lowerBound...season
            } else if runs.last?.contains(season) != true {
                runs.append(season...season)
            }
        }
        let numbers = runs.map { $0.count == 1 ? String($0.lowerBound) : "\($0.lowerBound)–\($0.upperBound)" }
            .formatted(.list(type: .and))
        return Set(seasons).count == 1 ? String(localized: "Season \(numbers)") : String(localized: "Seasons \(numbers)")
    }

    /// The seasons asked for, and whether it's for 4K: "Seasons 1–2 · 4K". Nil for a movie in HD.
    var askedForLabel: String? {
        let parts = [seasonsLabel, is4K ? String(localized: "4K") : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// When it was asked for, from `now`: "3 days ago", "yesterday".
    @MainActor func requestedAtLabel(now: Date) -> String? {
        requestedAt.map { Self.relativeFormatter.localizedString(for: min($0, now), relativeTo: now) }
    }

    /// One for every label, made once: Requests' cells each ask for one whenever focus moves.
    @MainActor private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.unitsStyle = .full
        return formatter
    }()

    /// Who asked and when: "Alex · 3 days ago", as far as it's known.
    @MainActor func requesterLabel(now: Date) -> String? {
        let parts = [requestedBy, requestedAtLabel(now: now)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Where it has got to, in a word or two: "Pending", "Approved", "Downloading", "Declined",
    /// "Available", as Seerr's own page says.
    var statusName: String? {
        switch status {
        case .requested: String(localized: "Pending")
        case .approved: String(localized: "Approved")
        case .downloading: String(localized: "Downloading")
        case .declined: String(localized: "Declined")
        case .partiallyAvailable: String(localized: "Partially Available")
        case .available: String(localized: "Available")
        case .notRequested: nil
        }
    }
}

extension MediaRequest.Status {
    /// Where asking for one of a show's seasons has got to, in Seerr's words for it: "Not Requested",
    /// "Pending", "Approved", "Downloading · 40%", "Partially Available", "Available".
    var seasonStatusName: String {
        switch self {
        case .notRequested, .declined: String(localized: "Not Requested")
        case .requested: String(localized: "Pending")
        case .approved: String(localized: "Approved")
        case .downloading(let progress):
            String(localized: "Downloading · \(progress.formatted(.percent.precision(.fractionLength(0))))")
        case .partiallyAvailable: String(localized: "Partially Available")
        case .available: String(localized: "Available")
        }
    }
}
