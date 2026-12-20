import Observation
import PortfolioShared
import PortfolioSharedUI

/// Request from a card (#100): a poster's plus, widened or not, or its context menu's Request, which open
/// Request's choices (`RequestOptionsView`) where they're pressed, without going to the title's page. It makes the
/// card's Request (`MovieRequestViewModel`) as it's pressed, and holds it while its choices are open,
/// while it asks, and while the alert says why it couldn't, then lets go of it, so a poster holds nothing
/// of Seerr's while nobody's asking.
///
/// Someone with nothing to choose still gets the panel, with nothing in it but Request
/// (`MovieRequestViewModel.confirmsWithoutChoices`), where the TV and the page ask at once: a plus in a
/// poster's corner is easily pressed by mistake (mine).
@MainActor
@Observable
final class CardRequestViewModel {
    let card: MediaCardViewModel
    /// The card's Request, while there's anything to show of it.
    private(set) var request: MovieRequestViewModel?

    init(card: MediaCardViewModel) {
        self.card = card
    }

    /// Opens Request's choices, making the card's Request with `makeRequest` if it hasn't one, or once
    /// Seerr has said what there is to choose: a show's seasons and a collection's movies are asked for
    /// first.
    func start(making makeRequest: (MediaCardViewModel) -> MovieRequestViewModel?) {
        if request == nil {
            guard let made = makeRequest(card) else { return }
            made.confirmsWithoutChoices = true
            request = made
        }
        request?.request()
        releaseIfDone()
    }

    /// Request's choices, while they're open.
    var options: MovieRequestOptionsViewModel? {
        request?.requestOptions
    }

    /// Whether it's finding out what there is to choose, or asking.
    var isAsking: Bool {
        request?.isRequesting == true
    }

    /// Why it couldn't ask, for an alert.
    var failure: String? {
        request?.failure
    }

    var failureTitle: String {
        request?.failureTitle ?? ""
    }

    /// Whether anything of it shows, or is about to: its choices, its asking, or why it couldn't.
    var isActive: Bool {
        options != nil || isAsking || failure != nil
    }

    /// Closes its choices without asking.
    func closeOptions() {
        options?.back()
        releaseIfDone()
    }

    func dismissFailure() {
        request?.dismissFailure()
        releaseIfDone()
    }

    /// Lets go of the card's Request once nothing of it shows: called as its asking ends.
    func releaseIfDone() {
        guard request != nil, !isActive else { return }
        request = nil
    }
}
