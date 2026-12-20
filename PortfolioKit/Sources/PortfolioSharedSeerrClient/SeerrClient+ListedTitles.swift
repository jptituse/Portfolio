import Foundation
import PortfolioShared

extension SeerrClient {
    /// A title beyond the server as one of Seerr's lists describes it, from that description's JSON exactly
    /// as Seerr wrote it, as Portfolio's plugin passes Seerr's titles on in Home's rows: a movie's
    /// `MovieResult` (or a person's credit on one, which has its fields), else, for `isShow`, a show's
    /// `TvResult`, with where asking for it has got to. Nil if it isn't one.
    public static func listedTitle(fromJSON data: Data, isShow: Bool) -> MediaItem? {
        let decoder = JSONDecoder()
        if isShow {
            return (try? decoder.decode(SeerrAPI.ShowResult.self, from: data)).map { MediaItem($0) }
        }
        return (try? decoder.decode(SeerrAPI.MovieResult.self, from: data)).map { MediaItem($0) }
    }
}
