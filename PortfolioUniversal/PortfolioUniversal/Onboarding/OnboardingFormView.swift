import SwiftUI

/// A step of adding a server: its heading, then its fields and buttons, centered at a width that reads
/// well in a wide window and fills an iPhone's, and centered top to bottom while they're shorter than it.
struct OnboardingFormView<Heading: View, Content: View>: View {
    @ViewBuilder let heading: Heading
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: Metrics.spacing) {
                heading
                    .multilineTextAlignment(.center)
                VStack(spacing: Metrics.fieldSpacing) {
                    content
                }
                .textFieldStyle(.roundedBorder)
            }
            .padding(Metrics.padding)
            .frame(maxWidth: Metrics.width)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
    }
}

extension OnboardingFormView {
    struct Metrics {
        static var spacing: CGFloat { 28 }
        static var fieldSpacing: CGFloat { 14 }
        static var padding: CGFloat { 24 }
        static var width: CGFloat { 460 }
    }
}
