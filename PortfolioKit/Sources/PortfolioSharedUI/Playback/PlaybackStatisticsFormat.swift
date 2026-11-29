import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine

/// The words and units the player's Stats show `PlaybackStatistics` in: a column each for the stream,
/// the picture, the sound and how playback is keeping up, each a list of rows, leaving out any whose
/// value isn't known.
enum PlaybackStatisticsFormat {
    // MARK: Columns

    /// How the server sends what's open: Direct Play, Remux or Transcode, why, in what, and how fast it
    /// says.
    static func streamRows(_ statistics: PlaybackStatistics) -> [PlayerInfoViewModel.StatsRow] {
        guard let stream = statistics.stream else { return [] }
        return rows([
            ("Play Method", playMethod(stream)),
            ("Why", stream.transcoding.flatMap { reasons($0.reasons) }),
            ("Container", containerName(statistics.container ?? stream.transcoding?.container ?? stream.file?.container)),
            ("Declared Bitrate", stream.declaredBitrate.map(bitrate)),
        ])
    }

    /// The picture: its codec, size and frame rate, dynamic range as the file has it and as the TV shows
    /// it, what became of Dolby Vision's enhancement layer, what decodes it, and any upscaling.
    static func videoRows(_ video: PlaybackStatistics.Video?) -> [PlayerInfoViewModel.StatsRow] {
        guard let video else { return [] }
        let codec = video.codec.map { [MediaVersion.Video.codecName($0), video.profile].compactMap { $0 }.joined(separator: " ") }
        return rows([
            ("Codec", codec),
            ("Resolution", resolution(video)),
            ("Dynamic Range", dynamicRange(from: video.dynamicRange, to: video.displayedRange)),
            ("Dolby Vision", dolbyVision(video)),
            ("Decoder", video.decoder),
            ("Upscaling", video.upscaling.map(upscaling)),
        ])
    }

    /// The sound: its codec with its layout and objects, how it reaches the speakers, whether it's
    /// shaped, and whether what reaches the speakers is the file's lossless sound.
    static func audioRows(_ audio: PlaybackStatistics.Audio?, stream: PlaybackStatistics.Stream? = nil) -> [PlayerInfoViewModel.StatsRow] {
        guard let audio else { return [] }
        return rows([
            ("Codec", audioCodec(audio)),
            ("Delivery", delivery(audio.delivery)),
            ("Shaping", shaping(audio.shaping)),
            ("Lossless", lossless(audio, stream: stream)),
        ])
    }

    // MARK: Lossless

    /// Whether what reaches the speakers is the file's lossless sound, and if not, why: "Lossless, passed
    /// through", "Lossless, decoded to PCM, only the bed plays", "Lost: the server transcodes it, TrueHD →
    /// AAC", "Lost: Downmix to Stereo reshapes it", or for a lossy file, "Lossy source (E-AC-3 Atmos)".
    /// Nil where it can't be told, such as where the system's player plays the file's sound itself.
    ///
    /// The file's sound is the server's description of it (`Stream.fileAudio`), else the engine's; what
    /// became of it is the engine's word (`delivery` and its pipeline), not guessed from codecs.
    static func lossless(_ audio: PlaybackStatistics.Audio, stream: PlaybackStatistics.Stream?) -> String? {
        let fileCodec = stream?.fileAudio?.codec ?? codecName(audio.codec)
        let fileProfile = stream?.fileAudio?.profile ?? audio.profile
        let fileSpatial = stream?.fileAudio?.spatialAudio ?? audio.spatialAudio
        let source = shortAudioName(codec: fileCodec, profile: fileProfile, spatialAudio: fileSpatial)
        guard let isLosslessSource = isLossless(codec: fileCodec, profile: fileProfile), let source else { return nil }
        guard isLosslessSource else { return "Lossy source (\(source))" }
        if stream?.method == .transcode {
            guard let output = stream?.transcoding?.audioCodec(from: fileCodec) else { return "Lost: the server transcodes it" }
            if isLossless(codec: output, profile: nil) == true {
                return output == fileCodec?.lowercased() ? "Lossless, the server copies it" : "Lossless, the server makes it \(shortAudioName(codec: output, profile: nil, spatialAudio: nil) ?? output)"
            }
            let made = shortAudioName(codec: output, profile: nil, spatialAudio: nil) ?? output.uppercased()
            return "Lost: the server transcodes it, \(shortAudioName(codec: fileCodec, profile: fileProfile, spatialAudio: nil) ?? source) → \(made)"
        }
        if audio.shaping == .applied {
            let names = audio.shapedBy.map(shapingName)
            guard !names.isEmpty else { return "Lost: reshaped" }
            return "Lost: \(names.formatted(.list(type: .and))) \(names.count == 1 ? "reshapes" : "reshape") it"
        }
        let objects = fileSpatial.map { $0 == .dolbyAtmos ? "Atmos" : "DTS:X" }
        switch audio.delivery {
        case .passthrough:
            return objects.map { "Lossless, passed through with its \($0) objects" } ?? "Lossless, passed through"
        case .decoded:
            return decodedToPCM(objects: objects)
        case .reencoded:
            // AetherEngine names its bridge by what it encodes to: "DTS → FLAC bridge" (LoadOptions'
            // `.lossless` audio bridge, decoded to PCM and carried as FLAC, nothing lost) or "DTS → EAC3
            // bridge" (`.surroundCompat`, for receivers that take only Dolby Digital Plus).
            let pipeline = audio.pipeline ?? ""
            let file = shortAudioName(codec: fileCodec, profile: fileProfile, spatialAudio: nil) ?? source
            if pipeline.contains("FLAC bridge") {
                return "Lossless (\(file) → FLAC)" + (objects == nil ? "" : ", only the bed plays")
            }
            if pipeline.contains("EAC3 bridge") { return "Lost: \(file) → E-AC-3 for compatibility" }
            if let bed = renderedBed(pipeline, as: "PCM") { return "Lossless, \(objects ?? "Atmos") objects rendered for \(bed)" }
            if let bed = renderedBed(pipeline, as: "APAC") { return "Lost: objects rendered to APAC \(bed), which is lossy" }
            return nil
        case .systemPlayer, .none, .failed:
            return nil
        }
    }

    /// Decoded to PCM, which is lossless, its objects, if it has any, not rendered: only its bed plays.
    private static func decodedToPCM(objects: String?) -> String {
        objects == nil ? "Lossless, decoded to PCM" : "Lossless, decoded to PCM, only the bed plays"
    }

    /// The speaker layout a pipeline renders objects into as `format`, from AetherEngine's words:
    /// "7.1.4" from "TRUEHD Atmos → PCM 7.1.4".
    private static func renderedBed(_ pipeline: String, as format: String) -> String? {
        guard let range = pipeline.range(of: "→ \(format) ") else { return nil }
        let layout = pipeline[range.upperBound...].split(separator: " ").first.map(String.init)
        return layout?.isEmpty == false ? layout : nil
    }

    /// The codec the engine's decoder decodes, which its name can say how it does: "mp3float" is MP3.
    static func codecName(_ decoder: String?) -> String? {
        decoder.map { $0.replacingOccurrences(of: "float", with: "").replacingOccurrences(of: "_fixed", with: "") }
    }

    /// Whether sound in `codec` is lossless: TrueHD, FLAC, ALAC, PCM and DTS-HD MA are; nil if the codec
    /// isn't known.
    static func isLossless(codec: String?, profile: String?) -> Bool? {
        guard let codec = codec?.lowercased(), !codec.isEmpty else { return nil }
        if codec.hasPrefix("pcm") { return true }
        switch codec {
        case "truehd", "mlp", "flac", "alac": return true
        case "dts", "dca":
            let profile = profile?.uppercased() ?? ""
            return profile.contains("MA") || profile.contains("XLL")
        default: return false
        }
    }

    /// A sound codec's short name, with its objects: "TrueHD Atmos", "E-AC-3", "DTS-HD MA", "DTS:X".
    static func shortAudioName(codec: String?, profile: String?, spatialAudio: MediaVersion.SpatialAudio?) -> String? {
        guard let codec = codec?.lowercased(), !codec.isEmpty else { return nil }
        let name: String = switch codec {
        case "truehd", "mlp": "TrueHD"
        case "eac3": "E-AC-3"
        case "ac3": "AC-3"
        case "aac": "AAC"
        case "flac": "FLAC"
        case "alac": "ALAC"
        case "mp3": "MP3"
        case "opus": "Opus"
        case "vorbis": "Vorbis"
        case "dts", "dca":
            profile?.uppercased().contains("MA") == true ? "DTS-HD MA" : "DTS"
        default: codec.hasPrefix("pcm") ? "PCM" : codec.uppercased()
        }
        switch spatialAudio {
        case .dolbyAtmos: return "\(name) Atmos"
        case .dtsX: return name == "DTS" ? "DTS:X" : "\(name) (DTS:X)"
        case nil: return name
        }
    }

    private static func shapingName(_ kind: PlaybackStatistics.Audio.ShapingKind) -> String {
        switch kind {
        case .downmixToStereo: "Downmix to Stereo"
        case .enhanceDialogue: "Enhance Dialogue"
        case .reduceLoudSounds: "Reduce Loud Sounds"
        }
    }

    /// How playback is keeping up, and the TV's mode: the media's bitrate as it plays, what's arriving
    /// and how fast the connection is, the buffer, dropped frames, the refresh rate, and Match Content.
    static func playbackRows(_ live: PlaybackStatistics.Live?, display: DisplayMode?) -> [PlayerInfoViewModel.StatsRow] {
        rows([
            ("Media Bitrate", live?.bitrate.map(bitrate)),
            ("Received", live?.receivedBitrate.map(bitrate)),
            ("Throughput", live?.throughput.map(bitrate)),
            ("Buffer", live?.bufferAhead.map { buffer(ahead: $0, target: live?.bufferTarget) }),
            ("Dropped Frames", live?.droppedFrames.map { $0.formatted() }),
            ("Display", display.flatMap(displayMode)),
            ("Match Content", display.map { $0.matchesContent ? "On" : "Off" }),
            ("Mode Switch", display?.isSwitching == true ? "Under way" : nil),
        ])
    }

    // MARK: Units

    /// "24.3 Mbps": megabits a second, to one decimal.
    static func bitrate(_ bitsPerSecond: Int) -> String {
        String(format: "%.1f Mbps", Double(bitsPerSecond) / 1_000_000)
    }

    /// "42 s", in whole seconds.
    static func seconds(_ duration: Duration) -> String {
        "\(Int(duration.inSeconds.rounded())) s"
    }

    /// "42 s of 60 s", or "42 s" without a target.
    static func buffer(ahead: Duration, target: Duration?) -> String {
        guard let target else { return seconds(ahead) }
        return "\(seconds(ahead)) of \(seconds(target))"
    }

    /// "23.976 Hz" for a fractional rate, to three decimals; "60 Hz" for a whole one.
    static func refreshRate(_ hertz: Double) -> String {
        let whole = hertz.rounded()
        if abs(hertz - whole) < 0.0005 { return "\(Int(whole)) Hz" }
        return String(format: "%.3f Hz", hertz)
    }

    // MARK: Words

    /// "Direct Play", "Remux" (the server repackages the picture as it is) or "Transcode".
    static func playMethod(_ stream: PlaybackStatistics.Stream) -> String {
        switch stream.method {
        case .directPlay: "Direct Play"
        case .transcode: stream.transcoding?.keepsPicture == true ? "Remux" : "Transcode"
        }
    }

    /// The server's reasons for making a stream, in its order of importance: "Video codec, Audio
    /// channels". Nil without any.
    static func reasons(_ reasons: Set<PlaybackSource.Transcoding.Reason>) -> String? {
        let ordered: [(PlaybackSource.Transcoding.Reason, String)] = [
            (.bitrate, "Bitrate limit"), (.container, "Container"), (.videoCodec, "Video codec"),
            (.videoProfile, "Video profile"), (.videoLevel, "Video level"), (.videoResolution, "Resolution"),
            (.videoBitDepth, "Bit depth"), (.videoFrameRate, "Frame rate"), (.videoDynamicRange, "Dynamic range"),
            (.video, "Video"), (.audioCodec, "Audio codec"), (.audioChannels, "Audio channels"),
            (.audio, "Audio"), (.audioTrack, "Audio track"), (.subtitles, "Burned-in subtitles"), (.other, "Other"),
        ]
        let names = ordered.filter { reasons.contains($0.0) }.map(\.1)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    /// What Dolby Vision's Profile 7 enhancement layer became, from what kind it is and how it was
    /// handled, apart: "Profile 7 MEL → 8.1, nothing lost", "Profile 7 FEL → 8.1, enhancement layer
    /// dropped", "Profile 7 FEL, composed". Any other Dolby Vision picture is its profile and level.
    static func dolbyVision(_ video: PlaybackStatistics.Video) -> String? {
        guard case .dolbyVision(let profile, let level, let compatibility, _, _) = video.dynamicRange else { return nil }
        guard let layer = video.enhancementLayer else {
            let name = profile.map { "Profile \($0)" + (compatibility.map { ".\($0)" } ?? "") }
            let parts = [name, level.map { "Level \($0)" }].compactMap { $0 }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
        return enhancementLayer(layer, profile: profile ?? 7)
    }

    /// "Profile 7 MEL → 8.1, nothing lost" and the like.
    static func enhancementLayer(_ layer: PlaybackStatistics.Video.EnhancementLayer, profile: Int = 7) -> String {
        let kind = switch layer.kind {
        case .full: " FEL"
        case .minimal: " MEL"
        case .unknown: ""
        }
        let source = "Profile \(profile)\(kind)"
        switch (layer.handling, layer.kind) {
        case (.convertedToProfile81, .minimal): return "\(source) → 8.1, nothing lost"
        case (.convertedToProfile81, .full): return "\(source) → 8.1, enhancement layer dropped"
        case (.convertedToProfile81, .unknown): return "\(source) → 8.1"
        case (.composed, _): return "\(source), composed"
        case (.baseLayerOnly, _): return "\(source), base layer only"
        }
    }

    /// "HDR10", as the file has it and the TV shows it, or "Dolby Vision → HDR10" where they differ.
    static func dynamicRange(from file: MediaVersion.DynamicRange, to shown: MediaVersion.DynamicRange) -> String {
        file.name == shown.name ? file.name : "\(file.name) → \(shown.name)"
    }

    /// "3840 × 2160 · 23.976 fps".
    static func resolution(_ video: PlaybackStatistics.Video) -> String? {
        var parts: [String] = []
        if let width = video.width, let height = video.height, width > 0, height > 0 { parts.append("\(width) × \(height)") }
        if let rate = video.frameRate, rate > 0 {
            parts.append("\(rate.formatted(.number.precision(.fractionLength(0...3)))) fps" + (video.isInterlaced == true ? ", interlaced" : ""))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "1280 × 720 → 3840 × 2160, adding detail", or why it stopped.
    static func upscaling(_ upscaling: PlaybackStatistics.Video.Upscaling) -> String {
        if let reason = upscaling.stoppedBecause { return "Stopped: \(reason)" }
        let sizes = "\(upscaling.fromWidth) × \(upscaling.fromHeight) → \(upscaling.toWidth) × \(upscaling.toHeight)"
        return upscaling.addsDetail ? "\(sizes), adding detail" : sizes
    }

    /// "Dolby TrueHD 7.1 · Dolby Atmos".
    static func audioCodec(_ audio: PlaybackStatistics.Audio) -> String? {
        guard audio.codec != nil || audio.profile != nil else { return nil }
        let name = MediaVersion.Audio.formatName(codec: codecName(audio.codec), profile: audio.profile)
        let layout = audio.channelLayout.map { $0.prefix(1).uppercased() + $0.dropFirst() }
            ?? audio.channels.map { $0 == 2 ? "Stereo" : $0 == 1 ? "Mono" : "\($0) channels" }
        let objects: String? = switch audio.spatialAudio {
        case .dolbyAtmos: "Dolby Atmos"
        case .dtsX: "DTS:X"
        case nil: nil
        }
        let codec = [name.isEmpty ? nil : name, layout].compactMap { $0 }.joined(separator: " ")
        return [codec, objects].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func delivery(_ delivery: PlaybackStatistics.Audio.Delivery) -> String? {
        switch delivery {
        case .passthrough: "Passthrough"
        case .reencoded: "Decoded, re-encoded"
        case .decoded: "Decoded"
        case .systemPlayer: "Decoded by the system"
        case .none: nil
        case .failed: "Couldn't play"
        }
    }

    static func shaping(_ shaping: PlaybackStatistics.Audio.Shaping) -> String {
        switch shaping {
        case .off: "Off"
        case .applied: "On"
        case .unavailable: "Not for this stream"
        }
    }

    /// "23.976 Hz · HDR".
    static func displayMode(_ mode: DisplayMode) -> String? {
        let parts = [mode.refreshRate.map(refreshRate), mode.isHDR ? "HDR" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The container's usual name: "MKV" for Matroska, "MP4", "MPEG-TS".
    static func containerName(_ container: String?) -> String? {
        guard let container, !container.isEmpty else { return nil }
        let first = container.split(separator: ",").first.map(String.init)?.lowercased() ?? container.lowercased()
        switch first {
        case "matroska", "mkv", "webm": return container.lowercased().contains("webm") && first == "webm" ? "WebM" : "MKV"
        case "mov", "mp4", "m4v": return "MP4"
        case "mpegts", "ts": return "MPEG-TS"
        case "hls": return "HLS"
        default: return first.uppercased()
        }
    }

    /// The rows whose values are known.
    private static func rows(_ pairs: [(String, String?)]) -> [PlayerInfoViewModel.StatsRow] {
        pairs.compactMap { label, value in
            guard let value, !value.isEmpty else { return nil }
            return PlayerInfoViewModel.StatsRow(label: label, value: value)
        }
    }
}
