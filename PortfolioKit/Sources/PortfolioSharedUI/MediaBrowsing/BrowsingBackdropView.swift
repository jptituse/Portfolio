import PortfolioSharedPlaybackEngine
import SwiftUI

/// Behind a browsing view, filling the screen: the art of the item focus rests on, frosted, so the view
/// takes on its colors (`BrowsingBackdropViewModel`). Each item's fades in over the last, which goes
/// once it's covered. It never moves, and everything in the view draws over it: cards growing out of
/// their posters, and the pages over them, cover it.
public struct BrowsingBackdropView: View {
    let viewModel: BrowsingBackdropViewModel

    public init(viewModel: BrowsingBackdropViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let layers = viewModel.layers
        Color.clear
            .overlay {
                ZStack {
                    ForEach(layers) { layer in
                        Image(decorative: layer.image, scale: 1)
                            .resizable()
                            .scaledToFill()
                            // The first fades in over nothing, and each after over the one showing, which
                            // goes at once once it's covered. Opacity alone, of a view that doesn't move.
                            .transition(.asymmetric(insertion: .opacity.animation(.easeInOut(duration: viewModel.crossFade.inSeconds)), removal: .identity))
                    }
                }
            }
            .clipped()
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

