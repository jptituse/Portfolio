import Foundation
import PortfolioSharedUI

/// A picture Settings draws on iPhone, iPad and Mac, beside a row or atop a menu's page: the shared
/// menus' tiles, as the system's settings lists draw theirs.
enum SettingsIcon: Hashable {
    /// A top-level menu's symbol, white on a rounded square of its own color.
    case symbol(String)
    /// A symbol on its own, such as Remove Picture's.
    case glyph(String)
    /// An icon, such as a server's or Seerr's, rounded, with a symbol until it loads.
    case image(URL?, placeholder: String)
    /// Someone's picture, in a circle, with a symbol until it loads or if they have none.
    case person(URL?, placeholder: String)
    /// One of the pictures someone can choose.
    case profilePicture(ProfilePicture)
    /// Portfolio's own icon, atop About.
    case portfolio

    /// A row's own tile: a symbol as it is, else a picture.
    init(_ tile: SettingsMenu.Tile, isPerson: Bool) {
        switch tile {
        case .symbol(let symbol): self = .glyph(symbol)
        case .image(let url, let placeholder): self = isPerson ? .person(url, placeholder: placeholder) : .image(url, placeholder: placeholder)
        case .profilePicture(let picture): self = .profilePicture(picture)
        }
    }

    /// A menu's picture, if it has one rather than a symbol: someone's, or an icon.
    init?(picture tile: SettingsMenu.Tile, isPerson: Bool) {
        if case .symbol = tile { return nil }
        self.init(tile, isPerson: isPerson)
    }
}
