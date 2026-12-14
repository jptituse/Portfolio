import SwiftUI

extension View {
    /// A filter in a row of them, on while it's the one chosen, as Search's and a library's filters are:
    /// on iPhone and iPad, a capsule filled while it's chosen (`FilterCapsule`); on a Mac, a recessed
    /// button of a scope bar, as Finder's (both mine).
    func filterToggleStyle() -> some View {
        #if os(macOS)
        toggleStyle(.button)
            .buttonStyle(.accessoryBar)
        #else
        toggleStyle(FilterCapsuleToggleStyle())
        #endif
    }
}

#if os(iOS)
/// A filter as a capsule, filled while it's chosen, on iPhone and iPad.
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

/// A filter's capsule: white with dark text while it's chosen, else a faint gray (mine), lit under an
/// iPad's pointer.
struct FilterCapsule: ViewModifier {
    let isChosen: Bool

    func body(content: Content) -> some View {
        content
            .font(Metrics.font)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Metrics.horizontalPadding)
            .padding(.vertical, Metrics.verticalPadding)
            .foregroundStyle(isChosen ? AnyShapeStyle(.background) : AnyShapeStyle(.primary))
            .background(isChosen ? AnyShapeStyle(.primary) : AnyShapeStyle(.fill.tertiary), in: .capsule)
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
            .hoverEffect(.highlight)
            .animation(Metrics.choosing, value: isChosen)
    }
}

extension FilterCapsule {
    struct Metrics {
        static let horizontalPadding: CGFloat = 14
        static let verticalPadding: CGFloat = 7
        static var font: Font { .app(.subheadline).weight(.semibold) }
        static var choosing: Animation { .smooth(duration: 0.2) }
    }
}
#endif
