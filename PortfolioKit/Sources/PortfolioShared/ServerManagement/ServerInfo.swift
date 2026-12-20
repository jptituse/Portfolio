import Foundation

/// A media server the app has checked and can talk to.
public struct ServerInfo: Hashable, Sendable, Codable {
    /// The server's stable ID, which survives URL changes.
    public let id: String
    public let name: String
    /// The version the server reports, for display. Compatibility checks belong to the server
    /// integration that validated it.
    public let version: String
    /// The address the app reached the server at.
    public let url: URL

    /// Whether `other` is this server's ID, as an item, a library or a person from it names its server
    /// (Jellyfin's `ServerId`): whatever its case, and with or without a GUID's dashes, in case one of
    /// Jellyfin's answers writes it otherwise than its system info does.
    public func hasID(_ other: String) -> Bool {
        Self.normalized(id) == Self.normalized(other)
    }

    private static func normalized(_ id: String) -> String {
        id.lowercased().filter { $0 != "-" }
    }

    public init(id: String, name: String, version: String, url: URL) {
        self.id = id
        self.name = name
        self.version = version
        self.url = url
    }
}
