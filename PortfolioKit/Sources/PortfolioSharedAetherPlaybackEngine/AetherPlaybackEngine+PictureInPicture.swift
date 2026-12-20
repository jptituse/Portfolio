import AetherEngine
import AVKit
import Combine

extension AetherPlaybackEngine {
    /// What Picture in Picture's window shows the picture from now: the sample-buffer source of
    /// AetherEngine's own decoding, or the `AVPlayerLayer` of the file it hands AVPlayer, which it keeps
    /// across an item handed over in place. Neither while nothing with a picture is open, nor on the
    /// route that composes Dolby Vision's enhancement layer over AVPlayer's picture, whose window would
    /// be blank (`nativePlayerLayer`).
    static func pictureInPictureContent(of engine: AetherEngine) -> AnyObject? {
        if let source = engine.softwarePiPSource { return source }
        return engine.nativePlayerLayer
    }

    /// The system's controller for `content`, which on iPhone and iPad opens its window by itself as
    /// the app goes to the background while it plays, as the system's player does. A sample-buffer
    /// source's own (`makePictureInPictureController()`), whose playback delegate answers the window's
    /// buttons and its time from the engine.
    static func pictureInPictureController(for content: AnyObject) -> AVPictureInPictureController? {
        let controller: AVPictureInPictureController? = switch content {
        case let source as SoftwarePiPSource: source.makePictureInPictureController()
        case let layer as AVPlayerLayer: AVPictureInPictureController(playerLayer: layer)
        default: nil
        }
        #if os(iOS)
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        #endif
        return controller
    }

    /// Something `pictureInPictureContent(of:)` reads having changed: AetherEngine makes a new
    /// sample-buffer source with each software session, and the `AVPlayerLayer` with each AVPlayer it
    /// starts, and drops both as it stops. Each is published as it's about to change, so it's read in
    /// the task that hears this, once the change has landed.
    static func pictureLayerChanges(of engine: AetherEngine) -> AnyPublisher<Void, Never> {
        let changes: [AnyPublisher<Void, Never>] = [
            engine.$softwarePiPSource.map(Self.changed).eraseToAnyPublisher(),
            engine.$currentAVPlayer.map(Self.changed).eraseToAnyPublisher(),
            engine.$videoRoute.map(Self.changed).eraseToAnyPublisher(),
            engine.$isSessionReady.map(Self.changed).eraseToAnyPublisher(),
        ]
        return Publishers.MergeMany(changes).eraseToAnyPublisher()
    }
}
