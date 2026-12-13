import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A request's card, grown from its poster straight to full screen as a library's poster grows
/// (`MediaCardExpansionViewModel` moves it): what it asks for, as a full-screen card shows a title beyond
/// the server, its details with a part of their own saying who asked and when, what for, and where it
/// goes once approved; and in place of Play and the other actions, Approve and Decline, then Information,
/// with where it has got to beside them (`MediaRequestReviewActionsView`). Below it is the page a title
/// beyond the server has, from Seerr, which Down opens on its first row and Information at its facts,
/// with the same Approve and Decline at its top.
struct MediaRequestReviewView: View {
    let viewModel: MediaRequestReviewViewModel
    let expansion: MediaCardExpansionViewModel
    /// Where this view is, in global coordinates. It covers the screen.
    let globalFrame: CGRect
    var focus: FocusState<MediaRequestsFocus?>.Binding

    var body: some View {
        let frame = expansion.frame(in: globalFrame)
        ZStack(alignment: .topLeading) {
            MediaCardView(viewModel: viewModel.card)
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)

            if expansion.holdsFocus {
                MediaRequestReviewActionsView(review: viewModel, focus: focus, focusValue: .actions)
                    .padding(.leading, MediaCardView.Metrics.fullScreenDetailsLeadingPadding)
                    .padding(.bottom, MediaCardView.Metrics.detailsBottomMargin)
                    .frame(width: globalFrame.width, height: globalFrame.height, alignment: .bottomLeading)
                    // They fade out with the details as the card starts to shrink, keeping focus until
                    // the poster takes it back.
                    .opacity(viewModel.card.showsLabels ? 1 : 0)
                    .transition(.opacity)
            }
        }
        .frame(width: globalFrame.width, height: globalFrame.height, alignment: .topLeading)
        .environment(\.viewState, expansion.layer)
        .focusSection()
    }
}
