import Foundation

/// When each movie came out, and where, as TMDb lists it: in theaters, then on digital or disc.
extension MockSeerrServer.Movie {
    /// A release in one country, as TMDb lists it.
    public struct Release: Sendable {
        /// TMDb's kind: 1 Premiere, 2 Theatrical (limited), 3 Theatrical, 4 Digital, 5 Physical, 6 TV.
        public var type: Int
        /// "2026-03-10".
        public var date: String
        /// ISO 3166-1, "US".
        public var country: String

        public init(type: Int, date: String, country: String = "US") {
            self.type = type
            self.date = date
            self.country = country
        }

        public static let theatrical = 3
        public static let digital = 4
        public static let physical = 5

        /// A digital release on `date`.
        public static func digital(on date: String, in country: String = "US") -> Release {
            Release(type: digital, date: date, country: country)
        }

        /// A release on disc on `date`.
        public static func physical(on date: String, in country: String = "US") -> Release {
            Release(type: physical, date: date, country: country)
        }
    }

    /// A first release long enough ago that any movie is out at home by now: the date a test's movie has
    /// unless it says.
    public static let releasedLongAgo = "2010-07-16"

    /// The day `days` from today, in UTC, as TMDb gives dates: "2026-03-10".
    public static func date(daysFromNow days: Int) -> String {
        let day = Date.now.addingTimeInterval(Double(days) * 86_400)
        return day.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
    }
}

extension MockSeerrServer {
    /// `MovieDetails`' `releases`: TMDb's `release_dates` by country, the US's with its content rating,
    /// given on its theatrical release, then its other releases.
    func releasesJSON(_ movie: Movie) -> [String: Any] {
        var byCountry: [String: [[String: Any]]] = [:]
        if let certification = movie.certification {
            byCountry["US", default: []].append([
                "certification": certification,
                "type": Movie.Release.theatrical,
                "release_date": movie.releaseDate.map { "\($0)T00:00:00.000Z" } ?? "",
            ])
        }
        for release in movie.releases {
            byCountry[release.country, default: []].append([
                "certification": "",
                "type": release.type,
                "release_date": "\(release.date)T00:00:00.000Z",
                "note": "",
            ])
        }
        let results = byCountry.keys.sorted().map { ["iso_3166_1": $0, "release_dates": byCountry[$0] ?? []] as [String: Any] }
        return ["results": results]
    }
}
