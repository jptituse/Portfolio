import SwiftUI

extension View {
    /// A filter in a row of them, on while it's the one chosen, as Search's and a library's filters are: a
    /// capsule of glass, tinted with the accent color while it's chosen (`FilterCapsule`).
    func filterToggleStyle() -> some View {
        toggleStyle(FilterCapsuleToggleStyle())
    }
}

/// A filter as a capsule of glass, tinted while it's chosen.
struct FilterCapsuleToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .modifier(FilterCapsule(isChosen: configuration.isOn))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// A filter's capsule, in Liquid Glass (the owner's ask: "the genres buttons in the libraries views should
/// get the glass treatment"): clear glass, and while it's chosen, glass tinted with the accent color with
/// white text, as a page's Play and the chosen segment of a segmented control are (`glassProminent`,
/// `GlassSegmentedPicker`). It was a capsule filled white while chosen, else a faint gray, on iPhone and
/// iPad, and a scope bar's recessed button on a Mac, as Finder's (`accessoryBar`); Search's filters, in the
/// same style, have the glass too (mine). Lit under an iPad's pointer. On a Mac, its text is the size of
/// the Requests filter's segmented control's in the toolbar (`Font.macToolbarControl`, the owner's ask:
/// "make the font size of the glass buttons in the library views the same size as the segmented control
/// in macOS"), 13 points where the app's subheadline is 15, its padding in proportion (mine).
struct FilterCapsule: ViewModifier {
    let isChosen: Bool

    func body(content: Content) -> some View {
        content
            .font(Metrics.font)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Metrics.horizontalPadding)
            .padding(.vertical, Metrics.verticalPadding)
            .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .glassEffect(isChosen ? .regular.tint(.accentColor).interactive() : .regular.interactive(), in: .capsule)
            .contentShape(.capsule)
            #if os(iOS)
            .contentShape(.hoverEffect, .capsule)
            .hoverEffect(.highlight)
            #endif
            .animation(Metrics.choosing, value: isChosen)
    }
}

extension FilterCapsule {
    struct Metrics {
        static var horizontalPadding: CGFloat {
            #if os(macOS)
            12
            #else
            14
            #endif
        }
        static let verticalPadding: CGFloat = 7
        static var font: Font {
            #if os(macOS)
            .macToolbarControl
            #else
            .app(.subheadline).weight(.semibold)
            #endif
        }
        static var choosing: Animation { .smooth(duration: 0.2) }
    }
}
