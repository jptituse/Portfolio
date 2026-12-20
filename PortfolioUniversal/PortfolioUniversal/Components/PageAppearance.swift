import SwiftUI

extension EnvironmentValues {
    /// Whether the page this is on is under another page. On a Mac, a section draws its pages itself
    /// (`PageStack`), keeping a page under another alive, as a navigation stack does, so SwiftUI says
    /// nothing of it disappearing; elsewhere a navigation stack draws them, and it's always false.
    @Entry var pageIsCovered = false
}

extension View {
    /// Runs `action` as this appears, and on a Mac as the page it's on comes back out from under another
    /// (`pageIsCovered`), as a navigation stack's page appears again.
    func onPageAppear(perform action: @escaping () -> Void) -> some View {
        modifier(PageAppearance(appeared: action, disappeared: nil))
    }

    /// Runs `action` as this disappears, and on a Mac as another page covers the one it's on.
    func onPageDisappear(perform action: @escaping () -> Void) -> some View {
        modifier(PageAppearance(appeared: nil, disappeared: action))
    }

    /// Runs `action` as this appears, cancelling it as it disappears, as `task` does, and on a Mac also
    /// as another page covers the one it's on and comes off it again, as a navigation stack's page's task
    /// runs again as it appears again.
    func pageTask(_ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        modifier(PageTask(action: action))
    }
}

private struct PageAppearance: ViewModifier {
    let appeared: (() -> Void)?
    let disappeared: (() -> Void)?

    @Environment(\.pageIsCovered) private var isCovered

    func body(content: Content) -> some View {
        content
            .onAppear { if !isCovered { appeared?() } }
            .onDisappear { if !isCovered { disappeared?() } }
            .onChange(of: isCovered) { _, isCovered in
                // Outside the page's push, as a navigation stack's page appears and disappears.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    if isCovered { disappeared?() } else { appeared?() }
                }
            }
    }
}

private struct PageTask: ViewModifier {
    let action: @MainActor @Sendable () async -> Void

    @Environment(\.pageIsCovered) private var isCovered

    func body(content: Content) -> some View {
        let isCovered = isCovered
        content.task(id: isCovered) {
            guard !isCovered else { return }
            await action()
        }
    }
}
