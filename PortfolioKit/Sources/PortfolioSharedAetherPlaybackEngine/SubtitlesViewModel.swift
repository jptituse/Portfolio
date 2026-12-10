import AetherEngine
import AVFoundation
import CoreMedia
import Foundation
import Observation
import PortfolioSharedPlaybackEngine
import QuartzCore
import SwiftUI

/// The subtitles showing in an AetherEngine session, and how to draw them: in the user's caption style
/// (`CaptionStyle`), sized and placed as AetherEngine draws them into a picture itself, or, for an ASS
/// track while they're drawn as the file has them (Style's Original), by libass (`ASSRenderer`).
///
/// It mirrors the engine's cues and the time of the frame showing. Subtitles AVPlayer draws itself, on a
/// stream the server makes, aren't drawn again.
@MainActor
@Observable
final class SubtitlesViewModel {
    /// A cue showing now, ready to draw.
    struct Line: Identifiable {
        let id: Int
        let content: Content
        /// Whether the cue asks to be at the top of the picture, rather than at its bottom.
        let isAtTop: Bool

        enum Content {
            case text(AttributedString)
            /// A picture, with where it goes, normalized against `canvas` (zero for the video frame).
            case image(CGImage, position: CGRect, canvas: CGSize)
        }
    }

    /// The codecs AetherEngine hands over as raw ASS event lines (`LoadOptions.preserveASSMarkup`).
    static let assCodecs: Set<String> = ["ass", "ssa"]

    private var cues: [SubtitleCue] = []
    private var time: Double = 0
    private var activeTrack: Int?
    private var tracks: [TrackInfo] = []
    /// The header of an ASS file of its own, which its track doesn't carry.
    private var sidecarHeader: String?
    /// The video's size in pixels, once known, for where its picture sits on screen.
    var videoSize: CGSize?
    private(set) var style = CaptionStyle.current()
    /// Whether subtitles are drawn as the file has them, as the view says.
    private var drawsOriginal = false
    /// libass, drawing the active ASS track, while subtitles are drawn as the file has them.
    private(set) var assRenderer: ASSRenderer?
    /// How many sources are opening, whose tracks and fonts aren't known yet: a newer one can be asked
    /// for while one opens.
    @ObservationIgnored private var openingSources = 0

    /// What `assRenderer` draws: the track, its header and how many fonts the file carries.
    @ObservationIgnored private var assTrack: (id: Int, header: String, fontCount: Int)?
    /// The events `assRenderer` has been given.
    @ObservationIgnored private var addedEvents: Set<ASSRenderer.Event> = []
    /// The cues whose events `assRenderer` has been given, so they aren't read again: AetherEngine hands
    /// over every cue it holds, minutes of them, whenever one comes, and a song's karaoke comes hundreds
    /// of events at a time.
    @ObservationIgnored private var readCues: Set<CueKey> = []
    /// Whether `assRenderer` is drawing a frame, and what it was last asked to draw, so a frame isn't
    /// asked for while it's drawing one, nor again while nothing has changed, such as while paused.
    @ObservationIgnored private var isRenderingASS = false
    @ObservationIgnored private var lastASSRequest: (milliseconds: Int64, size: CGSize)?
    @ObservationIgnored private let engine: AetherEngine
    @ObservationIgnored private var mirroring: [Task<Void, Never>] = []

    init(engine: AetherEngine) {
        self.engine = engine
        mirroring = [
            Task { [weak self, engine] in
                for await cues in engine.$subtitleCues.values { self?.cues = cues; self?.updateASS() }
            },
            Task { [weak self, engine] in
                for await seconds in engine.clock.$sourceTime.values { self?.time = seconds }
            },
            Task { [weak self, engine] in
                for await id in engine.$activeSubtitleTrackIndex.values { self?.activeTrack = id; self?.updateASS() }
            },
            Task { [weak self, engine] in
                for await tracks in engine.$subtitleTracks.values { self?.tracks = tracks; self?.updateASS() }
            },
            Task { [weak self, engine] in
                for await header in engine.$sidecarASSHeader.values { self?.sidecarHeader = header; self?.updateASS() }
            },
            Task { [weak self] in
                let changes = NotificationCenter.default.notifications(named: CaptionStyle.didChange)
                for await _ in changes.map({ _ in () }) { self?.style = CaptionStyle.current() }
            },
        ]
    }

    isolated deinit {
        mirroring.forEach { $0.cancel() }
    }

    /// Whether libass draws the subtitles showing, rather than `lines(keepingColors:)`.
    var drawsASS: Bool {
        assRenderer != nil
    }

    /// Draws subtitles as the file has them, if `drawsOriginal`, else in the caption style.
    func draw(original drawsOriginal: Bool) {
        guard drawsOriginal != self.drawsOriginal else { return }
        self.drawsOriginal = drawsOriginal
        updateASS()
    }

    /// Another source is opening: what libass was given was the last one's, even if the next has a
    /// track like it, such as the next episode's, so it draws nothing until the next is open.
    func sourceOpening() {
        openingSources += 1
        updateASS()
    }

    /// The source opening has opened, or failed to: its tracks and the fonts it carries are known, so
    /// libass starts afresh with them.
    func sourceOpened() {
        openingSources = max(0, openingSources - 1)
        updateASS()
    }

    /// The cues showing now, unless AVPlayer or libass draws them, with text in the colors the file gives
    /// it if `keepingColors`.
    func lines(keepingColors: Bool) -> [Line] {
        let track = tracks.first(where: { $0.id == activeTrack })
        guard track?.isNativelyRenderedSubtitle != true, !drawsASS else { return [] }
        let isASS = track.map { Self.assCodecs.contains($0.codec.lowercased()) } ?? false
        return cues.filter { $0.startTime <= time && time < $0.endTime }.compactMap {
            Self.line(for: $0, keepingColors: keepingColors, isASS: isASS)
        }
    }

    /// Has libass draw the frame that shows at `displayTime` (`CACurrentMediaTime`'s clock), `pixelSize`
    /// big, and hands it to `present` on libass's queue as soon as it's drawn, unless it's drawing one
    /// already or nothing has changed.
    func renderASS(
        forDisplayAt displayTime: CFTimeInterval,
        pixelSize: CGSize,
        present: @escaping @Sendable (ASSRenderer.Frame?) -> Void
    ) {
        guard let assRenderer, !isRenderingASS else { return }
        let seconds = presentationTime(atHostTime: displayTime)
        let milliseconds = ASSRenderer.milliseconds(seconds)
        if let lastASSRequest, lastASSRequest.milliseconds == milliseconds, lastASSRequest.size == pixelSize { return }
        lastASSRequest = (milliseconds, pixelSize)
        isRenderingASS = true
        assRenderer.render(at: seconds, frameSize: pixelSize, storageSize: videoSize) { [weak self] rendered in
            if case .frame(let frame) = rendered { present(frame) }
            Task { @MainActor in
                guard let self, self.assRenderer === assRenderer else { return }
                self.isRenderingASS = false
            }
        }
    }

    /// Where playback is on the cues' axis at `hostTime`, read off the timebase the picture is presented
    /// against, so it follows every frame: AetherEngine's clock (`time`) moves 10 times a second, which
    /// would step a karaoke line or a moving sign. On AVPlayer's route that's the item's, on the item's
    /// axis, which AetherEngine's map turns into the cues'; on its own decoder's, its own. The clock's,
    /// where neither says.
    func presentationTime(atHostTime hostTime: CFTimeInterval) -> Double {
        if let timebase = engine.softwarePresentationTimebase,
            let seconds = Self.seconds(of: timebase, atHostTime: hostTime) {
            return seconds
        }
        if let timebase = engine.currentAVPlayerItem?.timebase,
            let itemSeconds = Self.seconds(of: timebase, atHostTime: hostTime),
            let seconds = engine.presentationAxisMap.sourceSeconds(forItemSeconds: itemSeconds) {
            return seconds
        }
        return time
    }

    /// Where `timebase` is at `hostTime`, on `CACurrentMediaTime`'s clock, in seconds.
    nonisolated static func seconds(of timebase: CMTimebase, atHostTime hostTime: CFTimeInterval) -> Double? {
        let host = CMTime(seconds: hostTime, preferredTimescale: 1_000_000_000)
        let seconds = CMSyncConvertTime(host, from: CMClockGetHostTimeClock(), to: timebase).seconds
        return seconds.isFinite ? seconds : nil
    }

    /// Where the picture sits in `size`, filling as much as it can without being cropped.
    func videoRect(in size: CGSize) -> CGRect {
        guard let videoSize, videoSize.width > 0, videoSize.height > 0 else { return CGRect(origin: .zero, size: size) }
        let scale = min(size.width / videoSize.width, size.height / videoSize.height)
        let fitted = CGSize(width: videoSize.width * scale, height: videoSize.height * scale)
        return CGRect(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2, width: fitted.width, height: fitted.height)
    }

    /// The size of subtitle text over a picture `videoHeight` tall, as AetherEngine draws it, before the
    /// caption style scales it.
    func fontSize(forVideoHeight videoHeight: CGFloat) -> CGFloat {
        videoHeight * 0.05
    }

    /// Where a picture cue goes on a picture filling `videoRect`: its position on its canvas, the canvas
    /// laid across the picture's width and centered on it, as AetherEngine places them.
    static func imageRect(position: CGRect, canvas: CGSize, in videoRect: CGRect) -> CGRect {
        guard canvas.width > 0, canvas.height > 0 else {
            return CGRect(
                x: videoRect.minX + position.minX * videoRect.width,
                y: videoRect.minY + position.minY * videoRect.height,
                width: position.width * videoRect.width,
                height: position.height * videoRect.height
            )
        }
        let scale = videoRect.width / canvas.width
        return CGRect(
            x: videoRect.minX + position.minX * canvas.width * scale,
            y: videoRect.midY + (position.minY * canvas.height - canvas.height / 2) * scale,
            width: position.width * canvas.width * scale,
            height: position.height * canvas.height * scale
        )
    }

    /// `cue` ready to draw; for an ASS track's (`isASS`), raw event lines, the words alone
    /// (`ASSEventText`); nil when there are none, such as a cue that only draws.
    static func line(for cue: SubtitleCue, keepingColors: Bool, isASS: Bool = false) -> Line? {
        let isAtTop = (cue.placement?.alignment).map { (7...9).contains($0) } ?? false
        switch cue.body {
        case .text(let text) where isASS:
            let lasting = cue.endTime - cue.startTime
            let shown = text.split(separator: "\n").filter { !ASSEventText.isTemplateEventWithoutLength($0, lasting: lasting) }
            return ASSEventText.text(of: shown.joined(separator: "\n"))
                .map { Line(id: cue.id, content: .text($0.text), isAtTop: $0.isAtTop) }
        case .text(let text):
            return Line(id: cue.id, content: .text(AttributedString(text)), isAtTop: isAtTop)
        case .richText(let runs):
            let text = runs.reduce(into: AttributedString()) { text, run in
                var part = AttributedString(run.text)
                if keepingColors, let color = run.color {
                    part.foregroundColor = Color(red: Double(color.r) / 255, green: Double(color.g) / 255, blue: Double(color.b) / 255)
                }
                if run.isUnderlined { part.underlineStyle = .single }
                if run.isStruckThrough { part.strikethroughStyle = .single }
                if run.isBold || run.isItalic {
                    part.inlinePresentationIntent = [run.isBold ? .stronglyEmphasized : [], run.isItalic ? .emphasized : []]
                }
                text += part
            }
            return Line(id: cue.id, content: .text(text), isAtTop: isAtTop)
        case .image(let image):
            return Line(id: cue.id, content: .image(image.cgImage, position: image.position, canvas: image.canvasSize), isAtTop: false)
        }
    }

    /// Makes libass draw the active track while subtitles are drawn as the file has them and it's ASS
    /// with a header (its own, or its file's), afresh whenever that track, its header or the fonts change,
    /// and gives it the events it hasn't had.
    private func updateASS() {
        let wanted = drawsOriginal && openingSources == 0 ? activeASSTrack() : nil
        if wanted?.id != assTrack?.id || wanted?.header != assTrack?.header || wanted?.fontCount != assTrack?.fontCount {
            assTrack = wanted
            addedEvents = []
            readCues = []
            isRenderingASS = false
            lastASSRequest = nil
            assRenderer = wanted.flatMap { ASSRenderer(header: $0.header, fonts: engine.fontAttachments) }
        }
        guard let assRenderer else { return }
        var events: [(start: Double, cue: Int, line: Int, event: ASSRenderer.Event)] = []
        for cue in cues {
            guard case .text(let text) = cue.body,
                  readCues.insert(CueKey(start: cue.startTime, end: cue.endTime, text: text)).inserted else {
                continue
            }
            // AetherEngine shows a template's events that last no time for 5 s.
            for (index, line) in text.split(separator: "\n").enumerated() where ASSEventText.body(of: line) != nil
                && !ASSEventText.isTemplateEventWithoutLength(line, lasting: cue.endTime - cue.startTime) {
                let event = ASSRenderer.Event(line: String(line), start: cue.startTime, end: cue.endTime)
                if addedEvents.insert(event).inserted { events.append((cue.startTime, cue.id, index, event)) }
            }
        }
        guard !events.isEmpty else { return }
        // In the order the file has them, by when they start and, starting together, as AetherEngine
        // decoded them (numbering its cues as it does, though it lists the later first): libass draws
        // events of a layer whose ReadOrders tie in the order they're added (`ASSRenderer.add(_:)`).
        assRenderer.add(events.sorted { ($0.start, $0.cue, $0.line) < ($1.start, $1.cue, $1.line) }.map(\.event))
        // What's showing may have changed though the time hasn't, such as while paused.
        lastASSRequest = nil
    }

    /// A cue as `readCues` knows it: not by AetherEngine's number for it, which can start over as it opens
    /// the file again.
    private struct CueKey: Hashable {
        let start: Double
        let end: Double
        let text: String
    }

    /// The active track, if it's ASS that AVPlayer doesn't draw, with its header.
    private func activeASSTrack() -> (id: Int, header: String, fontCount: Int)? {
        guard let track = tracks.first(where: { $0.id == activeTrack }),
            !track.isNativelyRenderedSubtitle,
            Self.assCodecs.contains(track.codec.lowercased()),
            let header = track.assHeader ?? (track.isExternal ? sidecarHeader : nil) else {
            return nil
        }
        return (track.id, header, engine.fontAttachments.count)
    }
}
