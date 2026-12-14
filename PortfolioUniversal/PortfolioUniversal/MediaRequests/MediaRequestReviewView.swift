import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A request's card and page, with Approve and Decline where Play would be.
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
                        .buttonStyle(.borderedProminent)
                        .disabled(!viewModel.canDecide)
                        .requestOptionsPopover(viewModel.approveOptions, heading: viewModel.card.item.name)
                    }
                    if viewModel.showsDecline {
                        Button(role: .destructive, action: viewModel.confirmDecline) {
                            Label(viewModel.declineTitle, systemImage: viewModel.declineSymbol)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!viewModel.canDecide)
                    }
                    if let statusMessage = viewModel.statusMessage {
                        Text(statusMessage)
                            .foregroundStyle(.secondary)
                    }
                }
                .controlSize(.large)
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle(viewModel.card.detailInfo.title)
        .toolbarTitleDisplayMode(.inline)
        .confirmationDialog(viewModel.declineConfirmationTitle, isPresented: $viewModel.isConfirmingDecline) {
            Button(viewModel.declineTitle, role: .destructive, action: viewModel.decline)
        } message: {
            Text(viewModel.declineConfirmationMessage)
        }
        .onAppear(perform: viewModel.refresh)
    }
}
