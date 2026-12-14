import SwiftUI

/// Someone, or a server, as a picture in a circle with a name under it, which lifts under the pointer.
struct ProfileTileView<Picture: View>: View {
    let name: String
    var detail: String?
    var isBusy = false
    let action: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        Button(action: action) {
            VStack(spacing: Metrics.spacing) {
                picture
                    .frame(width: Metrics.pictureSize, height: Metrics.pictureSize)
                    .clipShape(.circle)
                    .overlay {
                        if isBusy {
                            ProgressView()
                        }
                    }
                    .pointerLift(in: .circle)
                VStack(spacing: Metrics.textSpacing) {
                    Text(name)
                        .font(.app(.headline))
                    if let detail {
                        Text(detail)
                            .font(.app(.caption))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
            }
            .frame(width: Metrics.width)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

extension ProfileTileView {
    struct Metrics {
        static var pictureSize: CGFloat { 120 }
        static var width: CGFloat { 150 }
        static var spacing: CGFloat { 12 }
        static var textSpacing: CGFloat { 2 }
    }
}
