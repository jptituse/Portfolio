import SwiftUI

/// A symbol in a gray circle, in place of a picture: Someone Else, or Add Server.
struct ProfileSymbolView: View {
    let systemName: String

    var body: some View {
        Circle()
            .fill(.gray.opacity(Metrics.fillOpacity))
            .overlay {
                Image(systemName: systemName)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.semibold)
                    .padding(Metrics.symbolPadding)
            }
    }
}

extension ProfileSymbolView {
    struct Metrics {
        static let fillOpacity = 0.4
        static let symbolPadding: CGFloat = 38
    }
}
