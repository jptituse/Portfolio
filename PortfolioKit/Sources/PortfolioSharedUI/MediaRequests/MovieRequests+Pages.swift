import Foundation
import PortfolioShared

extension MovieRequests {
    /// The page below `card`, a movie, a show or a collection of movies beyond the server, filled from
    /// Seerr: its cast and crew from Seerr's credits, with TMDb's pictures; Seerr's suggestions like it
    /// beyond the server, as Related; what it's about; and its facts. A show's seasons and a collection's
    /// movies come first. Nothing comes from the server, which doesn't have it.
    ///
    /// As Seerr describes it, `card` takes on its item, with where asking for it has got to, which
    /// `updates` keeps.
    ///
    /// - Parameters:
    ///   - userDataUpdates: where the profile got to in what they've played here, for the cards of a
    ///     collection's movies on the server.
    ///   - keepsCardIdentity: whether `card` keeps its item's identifier as it takes on Seerr's
    ///     description: a request's card is keyed by the request, since a title can be asked for more
    ///     than once, and the card grows out of the request's poster and back by it. Its show's seasons
    ///     are kept under it too, so its page says where asking for each has got to.
    func page(for card: MediaCardViewModel, userDataUpdates: UserDataUpdates?, keepsCardIdentity: Bool = false) -> MediaDetailViewModel {
        if card.item.kind == .boxSet { return collectionPage(for: card, userDataUpdates: userDataUpdates) }
        return MediaDetailViewModel(
            card: card,
            // Seerr's details say where asking for it has got to as well, which `updates` takes on.
            loadDetails: { [self] in
                let id = card.item.id
                if card.item.kind == .series {
                    let found = try await show(card.item)
                    if keepsCardIdentity {
                        card.item = found.item.identified(as: id)
                        updates.update(found.seasons, for: id)
                    } else {
                        card.item = found.item
                    }
                    return found.details
                }
                let found = try await movie(card.item)
                card.item = keepsCardIdentity ? found.item.identified(as: id) : found.item
                var details = found.details
                // The collection it's in, as its page names it, unless it's left out as adult content:
                // where asking for its movies has got to, so its poster says where asking for the
                // collection has.
                if let collection = details.collection {
                    if hides(collection) {
                        details.collection = nil
                    } else {
                        Task { _ = try? await self.collection(collection) }
                    }
                }
                return details
            },
            loadSimilar: { [self] in await suggestions(like: card.item, limit: MovieRequestViewModel.relatedCount) },
            images: images,
            requestUpdates: updates,
            describe: { SeerrFailure.message(for: $0, activity: card.item.kind == .series ? "finding this show" : "finding this movie") }
        )
    }
}
