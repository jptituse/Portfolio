import PortfolioShared

/// A title's TMDb community rating weighed by how many people gave it (#81, the owner's ask after hearing
/// TMDb has no trust-weighted score of its own), as IMDb weighs its Top 250's: a Bayesian average,
/// `(v × R + m × C) ÷ (v + m)`, of R, its own average out of 10, from v people, and C, `priorRating`, as if
/// m, `priorVotes`, more had given it that. TMDb gives only the plain average and how many gave it, which
/// Seerr passes on. So a title few have rated counts as little more than one nobody has, and one
/// thousands have rated stands on its own average: 9.2 from 11 people weighs about 4.9, and 8.4 from
/// 30,000 weighs 8.4. Search orders and cuts what Seerr finds by it (`SearchRanking`), and the adult
/// content filter trusts a title well rated by many (`isTrusted(_:)`). The numbers are mine, not checked
/// against TMDb's ratings at large, and the owner's to change.
enum WeightedRating {
    /// What a title nobody has rated counts as, out of 10: below Search's cutoff
    /// (`SearchRanking.minimumRating`), so it takes people's votes to lift a title over it.
    static let priorRating = 4.0
    /// How many people's votes `priorRating` counts as: with as many, a title's weighted rating is halfway
    /// between its own average and `priorRating`.
    static let priorVotes = 50.0

    /// `title`'s weighted rating, out of 10: `priorRating` for one nobody has rated, as TMDb rates no
    /// collection.
    static func of(_ title: MediaItem) -> Double {
        guard let rating = title.communityRating, let count = title.communityRatingCount, count > 0 else { return priorRating }
        let votes = Double(count)
        return (votes * rating + priorVotes * priorRating) / (votes + priorVotes)
    }

    /// How many people must have rated a title for the adult content filter to trust it (`isTrusted(_:)`).
    static let trustedVotes = 500
    /// The least weighted rating of a title the adult content filter trusts (`isTrusted(_:)`).
    static let trustedRating = 6.0

    /// Whether `title` is rated well by so many (`trustedVotes`, `trustedRating`) that it's taken for a
    /// real title, whatever the adult content filter's words or TMDb's keywords say of it
    /// (`MovieRequests.hides(_:)`): such as Sex Education or The Thomas Crown Affair, whose names have
    /// Moonfin's words. That's on the expectation that erotica is seldom rated by so many, and seldom so
    /// well; what TMDb or Seerr marks adult is left out all the same.
    static func isTrusted(_ title: MediaItem) -> Bool {
        (title.communityRatingCount ?? 0) >= trustedVotes && of(title) >= trustedRating
    }
}
