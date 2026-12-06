import Foundation

/// The key to The Movie Database's API the app ships with, for the logos Seerr's answers leave out
/// (`TMDbClient`): the owner's v3 API key, 32 hexadecimal digits, sent as the `api_key` query item. It
/// comes from the app's `Secrets.plist` (`init(secretsAt:)`), which git leaves out: written by hand on
/// the owner's Mac, and by `ci_scripts/ci_post_clone.sh` from Xcode Cloud's secret `TMDB_API_KEY`.
///
/// It's a secret, so it never shows as text: its description, debug description and mirror say only
/// what it is.
public struct TMDbKey: Hashable, Sendable {
    /// The key itself: only ever sent to TMDb.
    let value: String

    /// The key, if `text` is one: spaces and line breaks around it are left out. Nil if it isn't 32
    /// hexadecimal digits, such as nothing, or a build setting left unset, which TMDb would only turn
    /// down.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count == 32, text.allSatisfy(\.isHexDigit) else { return nil }
        value = text
    }

    /// The entry in `Secrets.plist` that holds the key: a string.
    public static let secretsEntry = "TMDbAPIKey"

    /// The key in the property list at `url`, the app's `Secrets.plist`: a dictionary whose `TMDbAPIKey`
    /// is the key, as a string. Nil without the file, without the entry, or if it isn't a key, so a build
    /// without it, as a fork's or a pull request's is, asks TMDb nothing.
    public init?(secretsAt url: URL) {
        guard let data = try? Data(contentsOf: url),
              let secrets = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let text = secrets[Self.secretsEntry] as? String
        else { return nil }
        self.init(text)
    }

    /// Signs `request` in with the key.
    func authorize(_ request: inout URLRequest) {
        guard let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "api_key", value: value)]
        request.url = components.url
    }
}

/// Never the key itself, so it can't end up in a log.
extension TMDbKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "TMDb API key" }

    public var debugDescription: String { description }

    public var customMirror: Mirror { Mirror(self, children: []) }
}
