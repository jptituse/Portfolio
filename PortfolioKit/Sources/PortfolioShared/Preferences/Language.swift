/// A language media can be in, to choose one to play audio or subtitles in.
public struct Language: Hashable, Sendable, Identifiable {
    /// Its ISO 639-2 code, such as "eng".
    public let code: String
    /// Its name, such as "English".
    public let name: String
    /// Its ISO 639-1 code, such as "en", where it has one and the server says: to find the device's own
    /// language among the server's, which names some by ISO 639-2's older codes ("fre", where the system
    /// says "fra").
    public let twoLetterCode: String?

    public var id: String { code }

    public init(code: String, name: String, twoLetterCode: String? = nil) {
        self.code = code
        self.name = name
        self.twoLetterCode = twoLetterCode
    }
}

/// The languages an account on a server prefers to play audio and subtitles in, by ISO 639-2 code, or
/// nil where it has no preference.
public struct LanguagePreferences: Hashable, Sendable {
    public let audio: String?
    public let subtitle: String?

    public init(audio: String? = nil, subtitle: String? = nil) {
        self.audio = audio
        self.subtitle = subtitle
    }
}
