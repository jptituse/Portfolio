import SwiftUI

extension View {
    /// Draws its text white and see-through, lightening what's behind it rather than laid over it in
    /// gray, as the system's vibrant text: it takes on the colors of the art or backdrop behind it. Rows'
    /// and sections' titles are drawn so, a little more solid (`vibrantTitle()`).
    ///
    /// - Parameter opacity: how much of the white there is: by default half, as an episode's show title
    ///   on its page, enough to read over a dark backdrop and little enough that the colors behind come
    ///   through.
    public func vibrant(opacity: Double = 0.5) -> some View {
        foregroundStyle(.white.opacity(opacity))
            .blendMode(.plusLighter)
    }

    /// A row's or section's title, see-through as `vibrant(opacity:)` draws it.
    public func vibrantTitle() -> some View {
        vibrant(opacity: sectionTitleOpacity)
    }
}

/// How much white a row's or section's title has: a bit see-through, the owner's call, at 70%; half was
/// too faint for titles.
private let sectionTitleOpacity = 0.7
