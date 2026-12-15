import SwiftUI

extension EnvironmentValues {
    /// How far up from the bottom of the picture's space something covers it, such as a player's
    /// controls, for an engine's subtitles to stay above.
    @Entry public var subtitlesBottomInset: CGFloat = 0
    /// Whether subtitles are drawn as the file has them (`CaptionStyle.original`, in the file's own
    /// colors), rather than in the user's caption style.
    @Entry public var drawsOriginalSubtitles = false
    /// Where an engine's subtitles go over a picture that covers its space rather than fitting it, such as
    /// a trailer playing in a card, else nil, for them to go over the picture as a player shows it.
    @Entry public var subtitlesPlacement: SubtitlesPlacement?
}

/// Subtitles laid over the space a picture covers, such as a trailer's in a card, at the space's top, where
/// a card's details, logo and buttons leave room, rather than over the picture as a player shows it.
public struct SubtitlesPlacement: Hashable, Sendable {
    /// The size of their text, before the caption style scales it.
    public var textSize: CGFloat
    /// How far below the space's top they start.
    public var topInset: CGFloat
    /// How much of the space's width their text can take.
    public var widthShare: CGFloat

    public init(textSize: CGFloat, topInset: CGFloat, widthShare: CGFloat) {
        self.textSize = textSize
        self.topInset = topInset
        self.widthShare = widthShare
    }
}
