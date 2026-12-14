import SwiftUI

extension View {
    /// On a Mac, the page's title in large type in the toolbar, as macOS's own apps title a page of their
    /// own such as a library (the owner's ask). iPhone and iPad already show such a page's title large.
    func largeTitleOnMac() -> some View {
        #if os(macOS)
        toolbarTitleDisplayMode(.inlineLarge)
        #else
        self
        #endif
    }
}
