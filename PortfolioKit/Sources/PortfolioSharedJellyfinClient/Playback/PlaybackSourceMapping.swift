import Foundation
import JellyfinAPI
import PortfolioShared

extension PlaybackSource.Transcoding {
    /// How `dto` says the server makes its stream, or nil if it makes none: why, from the stream's
    /// address, where Jellyfin puts its reasons (`TranscodeReasons`, such as "ContainerNotSupported,
    /// AudioCodecNotSupported"), the most it sends the picture and the sound at (`VideoBitrate`,
    /// `AudioBitrate`), the sound codecs the stream carries (`AudioCodec`), and the stream's container.
    init?(_ dto: MediaSourceInfo) {
        guard let path = dto.transcodingURL else { return nil }
        let components = URLComponents(string: path) ?? URLComponents(string: path.replacingOccurrences(of: " ", with: "%20"))
        let query = components?.queryItems ?? []
        func value(_ name: String) -> String? {
            query.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
        }
        let separators = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "+"))
        let reasons = (value("TranscodeReasons") ?? "").split(separator: ",")
            .map { $0.trimmingCharacters(in: separators) }
            .filter { !$0.isEmpty }
            .map { TranscodeReason(rawValue: $0).map(Reason.init) ?? .other }
        self.init(
            reasons: Set(reasons),
            container: dto.transcodingContainer,
            videoBitrate: value("VideoBitrate").flatMap { Int($0) },
            audioBitrate: value("AudioBitrate").flatMap { Int($0) },
            audioCodecs: (value("AudioCodec") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: separators).lowercased() }.filter { !$0.isEmpty }
        )
    }
}

extension PlaybackSource.Transcoding.Reason {
    init(_ reason: TranscodeReason) {
        self = switch reason {
        case .containerNotSupported: .container
        case .containerBitrateExceedsLimit, .videoBitrateNotSupported: .bitrate
        case .videoCodecNotSupported, .videoCodecTagNotSupported: .videoCodec
        case .videoProfileNotSupported: .videoProfile
        case .videoLevelNotSupported: .videoLevel
        case .videoResolutionNotSupported: .videoResolution
        case .videoBitDepthNotSupported: .videoBitDepth
        case .videoFramerateNotSupported: .videoFrameRate
        case .videoRangeTypeNotSupported: .videoDynamicRange
        case .refFramesNotSupported, .anamorphicVideoNotSupported, .interlacedVideoNotSupported, .videoRotationNotSupported,
            .unknownVideoStreamInfo:
            .video
        case .audioCodecNotSupported: .audioCodec
        case .audioChannelsNotSupported: .audioChannels
        case .audioProfileNotSupported, .audioSampleRateNotSupported, .audioBitDepthNotSupported, .audioBitrateNotSupported,
            .unknownAudioStreamInfo:
            .audio
        case .audioIsExternal, .secondaryAudioNotSupported: .audioTrack
        case .subtitleCodecNotSupported: .subtitles
        case .directPlayError, .streamCountExceedsLimit: .other
        }
    }
}
