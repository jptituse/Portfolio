import Foundation
import Testing

@testable import PortfolioSharedJellyfinClient

struct ClientIdentityTests {
    @Test func generatesTheDeviceIDOnceAndReusesIt() throws {
        let defaults = try #require(UserDefaults(suiteName: "ClientIdentityTests-\(UUID().uuidString)"))

        let first = ClientIdentity.persistentDeviceID(in: defaults)
        let second = ClientIdentity.persistentDeviceID(in: defaults)

        #expect(!first.isEmpty)
        #expect(first == second)
        #expect(defaults.string(forKey: ClientIdentity.deviceIDKey) == first)
    }

    @MainActor
    @Test func currentIdentityUsesThePersistedDeviceID() throws {
        let defaults = try #require(UserDefaults(suiteName: "ClientIdentityTests-\(UUID().uuidString)"))

        let identity = ClientIdentity.current(defaults: defaults)

        #expect(identity.deviceID == defaults.string(forKey: ClientIdentity.deviceIDKey))
        #expect(!identity.deviceName.isEmpty)
        #expect(!identity.clientName.isEmpty)
    }

    @Test(arguments: [
        ("Living, Room=\"TV\"", "Living RoomTV"),
        ("  Apple TV  ", "Apple TV"),
        (",,=", "Unknown"),
    ])
    func stripsCharactersThatBreakTheHeader(_ input: String, _ expected: String) {
        #expect(ClientIdentity.sanitized(input) == expected)
    }

    /// URLSession cuts a header off at its first character past ASCII, as a Mac's name has.
    @Test(arguments: [
        ("Sam\u{2019}s MacBook Pro", "Sam's MacBook Pro"),
        ("Café TV", "Cafe TV"),
        ("Zoë\u{201C}s\u{201D} iPad", "Zoes iPad"),
        ("Тест", "Test"),
        ("Line\nBreak", "LineBreak"),
    ])
    func spellsValuesInASCII(_ input: String, _ expected: String) {
        #expect(ClientIdentity.sanitized(input) == expected)
    }

    @Test func headerCarriesOnlyASCII() {
        let identity = ClientIdentity(clientName: "Portfolio", version: "1.2", deviceName: "Sam\u{2019}s MacBook Pro", deviceID: "abc")

        let header = identity.authorizationHeader(accessToken: nil)
        let isASCII = header.unicodeScalars.allSatisfy { $0.isASCII }

        #expect(isASCII)
        #expect(header.hasSuffix("Client=Portfolio, Version=1.2"))
    }
}
