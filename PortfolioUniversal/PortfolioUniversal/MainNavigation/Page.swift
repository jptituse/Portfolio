import PortfolioSharedUI

/// A page pushed onto a section: an item's, a title's beyond the server (its Request and its page from
/// Seerr), a request's to review, someone's, or a genre's movies and shows, from Search's browsing. Navigation values must be `Hashable`, so a page is
/// equal only to itself, by its view model's identity, as onboarding's steps are.
enum Page: Hashable {
    case item(MediaDetailViewModel)
    case request(MovieRequestViewModel)
    case review(MediaRequestReviewViewModel)
    case person(PersonDetailViewModel)
    case genre(LibraryViewModel)

    static func == (lhs: Page, rhs: Page) -> Bool {
        lhs.viewModel === rhs.viewModel
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(viewModel))
    }

    private var viewModel: AnyObject {
        switch self {
        case .item(let viewModel): viewModel
        case .request(let viewModel): viewModel
        case .review(let viewModel): viewModel
        case .person(let viewModel): viewModel
        case .genre(let viewModel): viewModel
        }
    }
}
