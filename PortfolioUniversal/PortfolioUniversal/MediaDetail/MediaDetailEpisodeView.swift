import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// An episode in its show's row, in two parts, as on the TV. Its still, with how long it is (or how far
/// along the user is and the time left), plays it. Under it, its number, name, what happens in it, its
/// file's format and audio languages, when it aired and its rating, open its own page. Its context menu
/// offers both, and Mark as Watched. Spoiler Protection blurs the still of one not watched yet and
/// leaves out what happens.
struct MediaDetailEpisodeView: View {
    let card: MediaCardViewModel
    /// Opens the episode's own page.
    let onOpen: () -> Void

    @Environment(\.playItem) private var play
    @Environment(\.markWatched) private var markWatched
    @Environment(\.hidesSpoilers) private var hidesSpoilers

    var body: some View {
        let isSpoiler = card.isSpoiler(hidingSpoilers: hidesSpoilers)
        VStack(alignment: .leading, spacing: Metrics.textSpacing) {
            Button {
                play(card.item, from: card.playStart)
            } label: {
                still(blurred: isSpoiler)
                    .frame(width: Metrics.stillSize.width, height: Metrics.stillSize.height)
                    .overlay(alignment: .bottomLeading) { playInfo }
                    .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
                    .pointerLift(in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(name)")
            .accessibilityValue(card.timeLeftLabel ?? "")

            Button(action: onOpen) {
                text(hidingOverview: isSpoiler)
                    .frame(width: Metrics.stillSize.width, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(isSpoiler ? "" : card.item.overview ?? "")
            .accessibilityHint("Opens the episode's page")
        }
        .contextMenu { menu }
    }

    /// "Episode 5, The Bridge".
    private var name: String {
        [MediaDetailEpisodesViewModel.number(of: card.item), card.item.name].compactMap(\.self).joined(separator: ", ")
    }

    @ViewBuilder private var menu: some View {
        Button(card.playLabel, systemImage: "play") { play(card.item, from: card.playStart) }
        if card.canResume {
            Button("Start from the Beginning", systemImage: "arrow.counterclockwise") { play(card.item, from: .beginning) }
        }
        Button("Go to Episode", systemImage: "info.circle", action: onOpen)
        if card.canMarkWatched {
            Button(
                card.isWatched ? String(localized: "Mark as Unwatched") : String(localized: "Mark as Watched"),
                systemImage: card.isWatched ? "checkmark.circle.fill" : "checkmark.circle"
            ) {
                Task { await markWatched(!card.isWatched, card.item) }
            }
        }
    }

    /// The episode's still, else its show's landscape art.
    private func still(blurred: Bool) -> some View {
        RemoteImageView(url: card.posterArtworkURL ?? card.landscapeArtworkURL) { image in
            image
                .resizable()
                .scaledToFill()
                .blur(radius: blurred ? Metrics.spoilerBlur : 0, opaque: true)
        } placeholder: {
            ImagePlaceholderView()
        }
    }

    /// "▶ 29m", or "▶ ━━ 12m" partway through, over the still's corner.
    private var playInfo: some View {
        HStack(spacing: Metrics.playInfoSpacing) {
            Image(systemName: "play.fill")
            if let progress = card.progress {
                Capsule()
                    .fill(.white.opacity(Metrics.barTrackOpacity))
                    .frame(width: Metrics.barWidth, height: Metrics.barHeight)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(.white)
                            .frame(width: Metrics.barWidth * progress)
                    }
            }
            if let remaining = card.timeRemainingLabel {
                Text(remaining)
            }
        }
        .font(.app(.caption).weight(.semibold))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius)
        .padding(Metrics.playInfoInset)
    }

    /// "EPISODE 1", its name, what happens, its format and languages, then when it aired and its rating.
    /// What happens always takes its lines, so the episodes line up.
    private func text(hidingOverview: Bool) -> some View {
        VStack(alignment: .leading, spacing: Metrics.lineSpacing) {
            if let number = MediaDetailEpisodesViewModel.number(of: card.item) {
                Text(number.uppercased())
                    .font(.app(.caption).weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(card.item.name)
                .font(.app(.headline))
                .lineLimit(1)
            Text(hidingOverview ? "" : card.item.overview ?? "")
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
                .lineLimit(Metrics.overviewLines, reservesSpace: true)
            tags
            HStack(spacing: Metrics.lineSpacing * 2) {
                if let aired = MediaDetailEpisodesViewModel.aired(card.item) {
                    Text(aired)
                }
                if let rating = card.item.officialRating {
                    DetailBadgeView(label: rating)
                }
            }
            .font(.app(.caption))
            .foregroundStyle(.secondary)
        }
    }

    /// Its file's format ("4K", "Dolby Vision") and its audio's languages ("EN", "JA"), boxed and small, as
    /// many as fit.
    @ViewBuilder private var tags: some View {
        let format = card.formatBadges
        let languages = card.audioLanguageTags
        if !format.isEmpty || !languages.isEmpty {
            ViewThatFits(in: .horizontal) {
                ForEach(Array(MediaDetailEpisodesViewModel.tagLines(format: format, languages: languages).enumerated()), id: \.offset) { _, line in
                    HStack(spacing: Metrics.tagSpacing) {
                        ForEach(line, id: \.self) { DetailBadgeView(label: $0) }
                    }
                    .fixedSize()
                }
            }
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }
}

extension MediaDetailEpisodeView {
    struct Metrics {
        static var stillSize: CGSize {
            #if os(macOS)
            CGSize(width: 320, height: 180)
            #else
            CGSize(width: 272, height: 153)
            #endif
        }
        static let cornerRadius: CGFloat = 12
        static let textSpacing: CGFloat = 10
        static let lineSpacing: CGFloat = 3
        static let overviewLines = 3
        static let spoilerBlur: CGFloat = 24
        static let playInfoSpacing: CGFloat = 6
        static let playInfoInset: CGFloat = 10
        static let barWidth: CGFloat = 30
        static let barHeight: CGFloat = 4
        static let barTrackOpacity = 0.4
        static let shadowOpacity = 0.5
        static let shadowRadius: CGFloat = 4
        static let tagSpacing: CGFloat = 4
    }
}
