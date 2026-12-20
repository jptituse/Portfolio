import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A request's card and page, with Approve and Decline where Play would be: who asked and when, what
/// for and where it goes among its details (`MediaDetailInfoViewModel.requestLines`), then the page of
/// what it asks for, from Seerr, as a title's beyond the server (`DetailSectionsView`).
struct MediaRequestReviewView: View {
    @Bindable var viewModel: MediaRequestReviewViewModel

    var body: some View {
        ScrollView {
            DetailHeaderView(card: viewModel.card) {
                HStack {
                    if viewModel.showsApprove {
                        Button(action: viewModel.approve) {
                            Label(viewModel.approveTitle, systemImage: viewModel.approveSymbol)
                        }
                        // Glass, as an item's Play is, and Decline beside it.
                        .buttonStyle(.glassProminent)
                        .disabled(!viewModel.canDecide)
                        .requestOptionsPopover(viewModel.approveOptions, heading: viewModel.card.item.name)
                    }
                    if viewModel.showsDecline {
                        Button(role: .destructive, action: viewModel.confirmDecline) {
                            Label(viewModel.declineTitle, systemImage: viewModel.declineSymbol)
                        }
                        .buttonStyle(.glass)
                        .disabled(!viewModel.canDecide)
                    }
                    if let statusMessage = viewModel.statusMessage {
                        Text(statusMessage)
                            .foregroundStyle(.secondary)
                    }
                }
                .controlSize(.actions)
            } below: {
                if let page = viewModel.page {
                    DetailSectionsView(page: page)
                }
            }
        }
        .detailPage(title: viewModel.card.detailInfo.title, page: viewModel.page)
        .confirmationDialog(viewModel.declineConfirmationTitle, isPresented: $viewModel.isConfirmingDecline) {
            Button(viewModel.declineTitle, role: .destructive, action: viewModel.decline)
        } message: {
            Text(viewModel.declineConfirmationMessage)
        }
        .onPageAppear(perform: viewModel.refresh)
        .pageTask { await viewModel.page?.load() }
    }
}
