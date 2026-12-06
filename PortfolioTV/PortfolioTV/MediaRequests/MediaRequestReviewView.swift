import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A request's card, grown from its poster straight to full screen as a library's poster grows
/// (`MediaCardExpansionViewModel` moves it): what it asks for, as a full-screen card shows an item, and
/// in place of Play and the other actions, Approve and Decline, with who asked, when, and where it has
/// got to beside them. Declining asks first, in a system alert, as Settings' confirmations do.
///
/// The button that approved or declined it stays, saying so, and keeps focus; the other goes, since
/// Seerr decides a request only once.
struct MediaRequestReviewView: View {
    @Bindable var viewModel: MediaRequestReviewViewModel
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
                actions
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
        .alert(viewModel.declineConfirmationTitle, isPresented: $viewModel.isConfirmingDecline) {
            Button("Decline", role: .destructive) { viewModel.decline() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(viewModel.declineConfirmationMessage)
        }
    }

    private var actions: some View {
        HStack(spacing: Metrics.spacing) {
            if viewModel.showsApprove {
                Button(viewModel.approveTitle, systemImage: viewModel.approveSymbol) {
                    viewModel.approve()
                }
                .buttonStyle(.glass)
                .focused(focus, equals: .approve)
                .accessibilityIdentifier("request.approve")
            }
            if viewModel.showsDecline {
                Button(viewModel.declineTitle, systemImage: viewModel.declineSymbol) {
                    viewModel.confirmDecline()
                }
                .buttonStyle(.glass)
                .focused(focus, equals: .decline)
                .accessibilityIdentifier("request.decline")
            }
            VStack(alignment: .leading, spacing: Metrics.lineSpacing) {
                if let line = viewModel.requestedLine {
                    Text(line)
                }
                if let message = viewModel.statusMessage {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                        .accessibilityIdentifier("request.status")
                }
            }
            .font(Metrics.messageFont)
            .lineLimit(2)
            .frame(maxWidth: Metrics.messageWidth, alignment: .leading)
            .animation(Metrics.change, value: viewModel.statusMessage)
        }
        .focusSection()
    }
}

extension MediaRequestReviewView {
    struct Metrics {
        /// As far apart as a card's actions, and as Request is from what it says.
        static let spacing: CGFloat = 24
        static let lineSpacing: CGFloat = 4
        static let messageFont = Font.callout
        static let messageWidth: CGFloat = 900
        static let change = Animation.easeInOut(duration: 0.25)
    }
}
