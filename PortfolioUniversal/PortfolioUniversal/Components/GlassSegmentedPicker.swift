import SwiftUI

/// A choice among a few, as a segmented control in Liquid Glass: a glass capsule holding the choices, the
/// one chosen on glass in the accent color, as Play is (`glassProminent`; the owner's ask: "make the
/// segmented controls also the same glass with the same tone pink highlight as the play button"). The
/// system's segmented control has no such look: its chosen segment stays gray whatever its tint (seen in a
/// test window on a Mac). Side by side there, the chosen segment's glass, tinted with the accent color,
/// looked the same pink as a `glassProminent` button's. The highlight slides to a new choice
/// (`matchedGeometryEffect`). VoiceOver reads it as the system's segmented control
/// (`accessibilityRepresentation`). In a toolbar on a Mac, its text is the toolbar's size, not the app's
/// (`isInToolbar`).
struct GlassSegmentedPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let choices: [Value]
    let isInToolbar: Bool
    let label: (Value) -> String

    @Namespace private var segments

    init(_ title: String, selection: Binding<Value>, choices: [Value], isInToolbar: Bool = false, label: @escaping (Value) -> String) {
        self.title = title
        _selection = selection
        self.choices = choices
        self.isInToolbar = isInToolbar
        self.label = label
    }

    var body: some View {
        GlassEffectContainer {
            HStack(spacing: 0) {
                ForEach(choices, id: \.self) { choice in
                    segment(choice)
                }
            }
            .background {
                if choices.contains(selection) {
                    Color.clear
                        .glassEffect(.regular.tint(.accentColor).interactive(), in: .capsule)
                        .matchedGeometryEffect(id: selection, in: segments, isSource: false)
                }
            }
            .animation(Metrics.choosing, value: selection)
            .padding(Metrics.inset)
            .glassEffect(.regular, in: .capsule)
        }
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(choices, id: \.self) { choice in
                    Text(label(choice)).tag(choice)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private func segment(_ choice: Value) -> some View {
        let isChosen = choice == selection
        return Button {
            selection = choice
        } label: {
            Text(label(choice))
                .font(isInToolbar ? Metrics.toolbarFont : Metrics.font)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, isInToolbar ? Metrics.toolbarHorizontalPadding : Metrics.horizontalPadding)
                .padding(.vertical, isInToolbar ? Metrics.toolbarVerticalPadding : Metrics.verticalPadding)
                // White on the accent color, as Play's title is.
                .foregroundStyle(isChosen ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .matchedGeometryEffect(id: choice, in: segments)
    }
}

extension GlassSegmentedPicker {
    struct Metrics {
        static var font: Font { .app(.callout).weight(.medium) }
        // Computed, as a generic type can't hold stored statics.
        static var horizontalPadding: CGFloat { 14 }
        static var verticalPadding: CGFloat { 6 }
        /// In a toolbar: on a Mac, the system's own size for a control's text (`Font.macToolbarControl`),
        /// as the toolbar's other items have it, where the app's callout is 16 (the owner's ask: "the font on
        /// macOS for the requests segmented control is way too big in comparison to the other nav bar
        /// items"), with its padding in proportion (mine); elsewhere, as anywhere.
        static var toolbarFont: Font {
            #if os(macOS)
            .macToolbarControl
            #else
            font
            #endif
        }
        static var toolbarHorizontalPadding: CGFloat {
            #if os(macOS)
            11
            #else
            horizontalPadding
            #endif
        }
        static var toolbarVerticalPadding: CGFloat {
            #if os(macOS)
            4
            #else
            verticalPadding
            #endif
        }
        /// The track's room around the chosen segment's glass.
        static var inset: CGFloat { 3 }
        static var choosing: Animation { .smooth(duration: 0.3) }
    }
}
