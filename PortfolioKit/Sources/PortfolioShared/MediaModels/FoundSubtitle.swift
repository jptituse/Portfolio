import Foundation

/// Subtitles a server's subtitle providers found for an item, such as OpenSubtitles', which the server can
/// download and keep beside the media, where every app sees them.
public struct FoundSubtitle: Identifiable, Hashable, Sendable {
    /// The provider's own, as the server hands it back to download it.
    public let id: String
    /// What its provider calls it: often the release it was made for.
    public let name: String
    /// Who found it, such as "Open Subtitles".
    public let provider: String?
    /// Its format, such as "srt".
    public let format: String?
    /// Its language, as a three-letter code.
    public let language: String?
    /// Whether it was made for this very file, by the file's hash, so it's in step with it.
    public let matchesFile: Bool
    /// Subtitles meant to show even with subtitles off, such as for signs and foreign dialogue.
    public let isForced: Bool
    /// Subtitles for the deaf and hard of hearing, with sounds described.
    public let isHearingImpaired: Bool
    /// Translated by a machine, or by AI, rather than by someone.
    public let isMachineTranslated: Bool
    /// How its provider's community rates it, if it says.
    public let rating: Double?
    /// How many times it's been downloaded, if its provider says.
    public let downloads: Int?

    public init(
        id: String,
        name: String,
        provider: String? = nil,
        format: String? = nil,
        language: String? = nil,
        matchesFile: Bool = false,
        isForced: Bool = false,
        isHearingImpaired: Bool = false,
        isMachineTranslated: Bool = false,
        rating: Double? = nil,
        downloads: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.format = format
        self.language = language
        self.matchesFile = matchesFile
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isMachineTranslated = isMachineTranslated
        self.rating = rating
        self.downloads = downloads
    }
}
