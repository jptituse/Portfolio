import PortfolioShared

/// What has focus on a person's page: who they are, a poster of something they're in, or the actions of
/// a card grown from a poster.
enum PersonDetailFocus: Hashable {
    /// Their name, birth and death and biography, at the top, which opens their whole biography.
    case about
    case poster(MediaItem.ID)
    /// A poster's card's actions, once it's full screen.
    case expanded(MediaItem.ID)
}
