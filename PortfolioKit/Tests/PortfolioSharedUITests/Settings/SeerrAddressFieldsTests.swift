import Foundation
import PortfolioSharedUI
import Testing

struct SeerrAddressFieldsTests {
    @Test(arguments: [
        ("192.168.1.10", "", "192.168.1.10"),
        ("192.168.1.10", "5055", "192.168.1.10:5055"),
        (" seerr.local ", " 8080 ", "seerr.local:8080"),
        ("https://example.com", "8443", "https://example.com:8443"),
        ("example.com/seerr", "443", "example.com:443/seerr"),
        ("http://example.com/seerr/", "5055", "http://example.com:5055/seerr/"),
        ("seerr.local:5055", "6000", "seerr.local:5055"),
        ("[::1]", "5055", "[::1]:5055"),
        ("[::1]:5055", "6000", "[::1]:5055"),
        ("", "5055", ""),
    ])
    func joinsTheHostAndPortAsTypedInOneField(_ host: String, _ port: String, _ address: String) {
        #expect(SeerrAddressFields(host: host, port: port).address == address)
    }

    @Test(arguments: [
        ("http://192.168.1.10:5055", "192.168.1.10", "5055"),
        ("https://seerr.example.com", "seerr.example.com", ""),
        ("https://example.com/seerr/", "example.com/seerr", ""),
        ("http://[::1]:5055", "[::1]", "5055"),
    ])
    func splitsAConnectedSeerrsAddress(_ url: String, _ host: String, _ port: String) throws {
        let fields = SeerrAddressFields(url: try #require(URL(string: url)))
        #expect(fields == SeerrAddressFields(host: host, port: port))
    }
}
