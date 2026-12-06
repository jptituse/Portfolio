import PortfolioShared
import PortfolioSharedUI

/// Where focus is in Requests: on a filter, a request's poster, or the Approve or Decline of the card
/// open over them.
enum MediaRequestsFocus: Hashable {
    case filter(MediaRequestFilter)
    case poster(MediaRequest.ID)
    case approve
    case decline
}
