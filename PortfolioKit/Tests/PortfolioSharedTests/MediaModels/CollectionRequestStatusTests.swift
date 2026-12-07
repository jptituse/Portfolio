import PortfolioShared
import Testing

/// Where asking for a collection of movies has got to, summed from where asking for each of its movies has.
struct CollectionRequestStatusTests {
    typealias Status = MediaRequest.Status

    @Test func isThereOnceEveryMovieIs() {
        #expect(Status(summing: [.available, .available]) == .available)
    }

    @Test func offersTheRestWhileSomeAreThereAndSomeArentAskedFor() {
        #expect(Status(summing: [.available, .notRequested]) == .partiallyAvailable)
        #expect(Status(summing: [.available, .requested, .declined]) == .partiallyAvailable)
    }

    @Test func canBeAskedForWhileNoneAreThereAndAnyArentAskedFor() {
        #expect(Status(summing: [.notRequested, .notRequested]) == .notRequested)
        #expect(Status(summing: [.requested, .notRequested]) == .notRequested)
        // One declined can be asked for again.
        #expect(Status(summing: [.approved, .declined]) == .notRequested)
    }

    @Test func isAsFarAlongAsTheLeastAdvancedOfTheRestOnceTheyreAllAskedFor() {
        #expect(Status(summing: [.requested, .requested]) == .requested)
        #expect(Status(summing: [.available, .requested, .downloading(progress: 0.5)]) == .requested)
        #expect(Status(summing: [.approved, .available, .approved]) == .approved)
        // Downloading, over all the rest, one not started counting as none of it.
        #expect(Status(summing: [.available, .approved, .downloading(progress: 0.5)]) == .downloading(progress: 0.25))
        #expect(Status(summing: [.downloading(progress: 1), .downloading(progress: 0.5)]) == .downloading(progress: 0.75))
    }

    @Test func countsAMoviePartlyThereAsThere() {
        #expect(Status(summing: [.partiallyAvailable, .available]) == .available)
    }

    @Test func hasNothingToAskForWithoutMovies() {
        #expect(Status(summing: []) == .notRequested)
    }
}
