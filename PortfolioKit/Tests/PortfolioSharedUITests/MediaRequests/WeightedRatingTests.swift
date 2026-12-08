import PortfolioShared
import Testing

@testable import PortfolioSharedUI

/// A title's TMDb rating weighed by how many people gave it, and which titles it's rated well enough by
/// enough people for the adult content filter to trust.
struct WeightedRatingTests {
    func title(rating: Double?, votes: Int?) -> MediaItem {
        MediaItem(id: "title", name: "Title", kind: .movie, communityRating: rating, communityRatingCount: votes, isOnServer: false)
    }

    @Test func weighsARatingTowardThePriorTheFewerGaveIt() {
        #expect(WeightedRating.of(title(rating: nil, votes: nil)) == WeightedRating.priorRating)
        #expect(WeightedRating.of(title(rating: 9, votes: 0)) == WeightedRating.priorRating)
        #expect(WeightedRating.of(title(rating: 9, votes: nil)) == WeightedRating.priorRating)
        // As many as the prior counts for: halfway.
        #expect(WeightedRating.of(title(rating: 8, votes: Int(WeightedRating.priorVotes))) == 6)
        #expect(abs(WeightedRating.of(title(rating: 9.2, votes: 11)) - 4.94) < 0.01)
        #expect(abs(WeightedRating.of(title(rating: 8.4, votes: 30_000)) - 8.4) < 0.01)
    }

    @Test func trustsOnlyATitleRatedWellByMany() {
        #expect(WeightedRating.isTrusted(title(rating: 7.5, votes: 4000)))
        #expect(WeightedRating.isTrusted(title(rating: 6.3, votes: WeightedRating.trustedVotes)))
        #expect(!WeightedRating.isTrusted(title(rating: 9, votes: WeightedRating.trustedVotes - 1)))
        #expect(!WeightedRating.isTrusted(title(rating: 5.9, votes: 11_000)))
        #expect(!WeightedRating.isTrusted(title(rating: nil, votes: nil)))
    }
}
