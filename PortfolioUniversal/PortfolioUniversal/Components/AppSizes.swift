import SwiftUI

extension Font {
    /// The text style `style`, on a Mac a size or two larger than macOS's own, which run small beside
    /// iPhone's and iPad's (the owner's ask: "make the fonts bigger on mac"); elsewhere `style` itself.
    /// A Mac has no Dynamic Type: `dynamicTypeSize` changes no text there (measured), so each style's size
    /// is set here (mine).
    static func app(_ style: Font.TextStyle) -> Font {
        #if os(macOS)
        let (size, weight) = macSize(of: style)
        return .system(size: size, weight: weight)
        #else
        return .system(style)
        #endif
    }

    #if os(macOS)
    /// Each style's size and weight on a Mac, against macOS's own: large title 26, title 22, title 2 17,
    /// title 3 15, headline 13 bold, body 13, callout 12, subheadline 11, footnote and captions 10. Larger
    /// again at the owner's ask ("on mac make the buttons and fonts a bit bigger still"), from 32, 26, 20,
    /// 17, 15, 15, 14, 13, 12, 12 and 11; the sizes mine.
    private static func macSize(of style: Font.TextStyle) -> (CGFloat, Font.Weight) {
        switch style {
        case .largeTitle: (36, .regular)
        case .title: (29, .regular)
        case .title2: (23, .regular)
        case .title3: (19, .regular)
        case .headline: (17, .bold)
        case .callout: (16, .regular)
        case .subheadline: (15, .regular)
        case .footnote: (14, .regular)
        case .caption: (14, .regular)
        case .caption2: (13, .regular)
        default: (17, .regular)
        }
    }
    #endif
}

extension ControlSize {
    /// The size of a page's main actions, such as Play, Info and Request: large, and on a Mac, whose
    /// controls run small, extra large (the owner's ask: "buttons as well"). A Mac's glass buttons size
    /// their text by their control size, never by the font around them (measured).
    static var actions: ControlSize {
        #if os(macOS)
        .extraLarge
        #else
        .large
        #endif
    }
}

extension View {
    /// On a Mac, text without a style of its own at the body's size (`Font.app(_:)`), and controls two
    /// sizes up from macOS's own (the owner's asks, the second "a bit bigger still": large, then extra
    /// large). Elsewhere, as they are.
    func appTextAndControls() -> some View {
        #if os(macOS)
        font(.app(.body))
            .controlSize(.extraLarge)
        #else
        self
        #endif
    }
}
