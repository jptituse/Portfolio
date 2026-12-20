import SwiftUI

extension View {
    /// On a Mac, no title in the toolbar (the owner's ask: "On macOS we also don't need the title text in
    /// the nav bar"), where it was in large type, as macOS's own apps title a page of their own: the title
    /// still names the window, in the Window menu, and to VoiceOver. iPhone and iPad show a page's title as
    /// they do.
    func hidesToolbarTitleOnMac() -> some View {
        #if os(macOS)
        toolbar(removing: .title)
        #else
        self
        #endif
    }
}
