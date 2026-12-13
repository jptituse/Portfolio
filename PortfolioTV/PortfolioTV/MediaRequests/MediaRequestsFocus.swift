import PortfolioShared
import PortfolioSharedUI

/// Where focus is in Requests: on a filter, a request's poster, or the actions of the card open over
/// them (Approve, or Decline once it's declined, first).
enum MediaRequestsFocus: Hashable {
    case filter(MediaRequestFilter)
    case poster(MediaRequest.ID)
    case actions
}
