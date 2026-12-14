import Foundation
import PortfolioSharedSeerrClient

/// A Seerr's address as a form of two fields has it (Settings on iPhone, iPad and Mac, the owner's ask):
/// its host, with a scheme or a path where it has them, and its port.
public struct SeerrAddressFields: Equatable, Sendable {
    public var host: String
    /// Empty for its scheme's own: HTTPS's, else Seerr's (`defaultPort`), as `SeerrClient` tries them.
    public var port: String

    /// The port Seerr listens on unless it's set up otherwise.
    public static let defaultPort = SeerrClient.defaultHTTPPort

    public init(host: String = "", port: String = "") {
        self.host = host
        self.port = port
    }

    /// Where a connected Seerr is: its host, with its path but not its scheme, as Settings shows its
    /// address, and its port, if its address names one.
    public init(url: URL) {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let path = (components?.path ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        // An IPv6 address in its brackets, whether or not Foundation leaves them on.
        let host = components?.host.map { $0.contains(":") && !$0.hasPrefix("[") ? "[\($0)]" : $0 } ?? ""
        self.init(host: path.isEmpty ? host : "\(host)/\(path)", port: components?.port.map(String.init) ?? "")
    }

    /// The address the two make, as it would be typed in one field: the port after the host, before
    /// any path, unless the host names a port of its own.
    public var address: String {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = port.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !port.isEmpty, !host.isEmpty else { return host }
        let authorityStart = host.range(of: "://")?.upperBound ?? host.startIndex
        let authorityEnd = host[authorityStart...].firstIndex(of: "/") ?? host.endIndex
        let authority = host[authorityStart..<authorityEnd]
        // A port of its own follows the last colon, past any IPv6 address's brackets.
        if let colon = authority.lastIndex(of: ":"), authority[colon...].allSatisfy({ $0 != "]" }) {
            return host
        }
        return "\(host[..<authorityEnd]):\(port)\(host[authorityEnd...])"
    }
}
