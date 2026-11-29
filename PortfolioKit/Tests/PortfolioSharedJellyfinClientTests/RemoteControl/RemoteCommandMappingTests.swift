import Foundation
import JellyfinAPI
import PortfolioShared
import Testing

@testable import PortfolioSharedJellyfinClient

/// Messages as Jellyfin's WebSocket sends them, read as the SDK's socket reads them.
struct RemoteCommandMappingTests {
    func command(_ json: String) throws -> RemoteCommand? {
        RemoteCommand(try JSONDecoder().decode(OutboundWebSocketMessage.self, from: Data(json.utf8)))
    }

    func playstate(_ command: String, extra: String = "") -> String {
        #"{"MessageType": "Playstate", "MessageId": "6c1b3f5e", "Data": {"Command": "\#(command)", "ControllingUserId": "a1b2c3"\#(extra)}}"#
    }

    func generalCommand(_ name: String, arguments: String) -> String {
        #"{"MessageType": "GeneralCommand", "MessageId": "9e8d7c6b", "Data": {"Name": "\#(name)", "ControllingUserId": "a1b2c3", "Arguments": \#(arguments)}}"#
    }

    @Test(arguments: [
        ("Pause", RemoteCommand.pause),
        ("Unpause", .unpause),
        ("PlayPause", .togglePlayPause),
        ("Stop", .stop),
        ("NextTrack", .next),
        ("PreviousTrack", .previous),
    ])
    func readsPlaystateCommands(_ name: String, _ expected: RemoteCommand) throws {
        #expect(try command(playstate(name)) == expected)
    }

    @Test func readsASeekToThePositionGivenInTicks() throws {
        // 1:02:03.5, in Jellyfin's ticks of 100 nanoseconds.
        let seek = try command(playstate("Seek", extra: #", "SeekPositionTicks": 37235000000"#))

        #expect(seek == .seek(to: .seconds(3723.5)))
    }

    @Test func leavesOutASeekWithNowhereToGo() throws {
        #expect(try command(playstate("Seek")) == nil)
    }

    @Test(arguments: ["Rewind", "FastForward"])
    func leavesOutPlaystateCommandsItDoesntTake(_ name: String) throws {
        #expect(try command(playstate(name)) == nil)
    }

    @Test func readsAMessageWithItsHeaderAndHowLongToShow() throws {
        let message = try command(generalCommand("DisplayMessage", arguments: #"{"Header": "Dinner", "Text": "It's on the table.", "TimeoutMs": "5000"}"#))

        #expect(message == .showMessage(header: "Dinner", text: "It's on the table.", duration: .seconds(5)))
    }

    @Test func readsAMessageWithoutAHeaderOrATimeout() throws {
        let message = try command(generalCommand("DisplayMessage", arguments: #"{"Header": " ", "Text": "Hello"}"#))

        #expect(message == .showMessage(header: nil, text: "Hello", duration: nil))
    }

    @Test func leavesOutAMessageWithNothingToSay() throws {
        #expect(try command(generalCommand("DisplayMessage", arguments: #"{"Header": "Message from Server", "Text": ""}"#)) == nil)
    }

    @Test func readsTheAudioTrackByItsStreamIndex() throws {
        #expect(try command(generalCommand("SetAudioStreamIndex", arguments: #"{"Index": "4"}"#)) == .selectAudioTrack(4))
    }

    @Test func readsSubtitlesByTheirStreamIndexAndMinusOneAsNone() throws {
        #expect(try command(generalCommand("SetSubtitleStreamIndex", arguments: #"{"Index": "6"}"#)) == .selectSubtitleTrack(6))
        #expect(try command(generalCommand("SetSubtitleStreamIndex", arguments: #"{"Index": "-1"}"#)) == .selectSubtitleTrack(nil))
    }

    @Test func leavesOutGeneralCommandsItDoesntTake() throws {
        #expect(try command(generalCommand("SetVolume", arguments: #"{"Volume": "40"}"#)) == nil)
        #expect(try command(generalCommand("GoHome", arguments: "{}")) == nil)
    }

    @Test func readsPlayFromTheStartIndexAtThePositionGiven() throws {
        let play = try command(#"""
        {"MessageType": "Play", "MessageId": "1f2e3d4c", "Data": {
            "ItemIds": ["episode-4", "episode-5", "episode-6"],
            "StartPositionTicks": 6000000000,
            "PlayCommand": "PlayNow",
            "ControllingUserId": "a1b2c3",
            "StartIndex": 1
        }}
        """#)

        #expect(play == .play(itemIDs: ["episode-5", "episode-6"], startPosition: .seconds(600)))
    }

    @Test func readsPlayFromTheBeginningWithoutAPosition() throws {
        let play = try command(#"{"MessageType": "Play", "Data": {"ItemIds": ["arrival"], "StartPositionTicks": 0, "PlayCommand": "PlayNow"}}"#)

        #expect(play == .play(itemIDs: ["arrival"], startPosition: nil))
    }

    @Test(arguments: ["PlayNext", "PlayLast"])
    func leavesOutAddingToWhatPlaysNext(_ playCommand: String) throws {
        #expect(try command(#"{"MessageType": "Play", "Data": {"ItemIds": ["arrival"], "PlayCommand": "\#(playCommand)"}}"#) == nil)
    }

    @Test func leavesOutMessagesThatArentCommands() throws {
        #expect(try command(#"{"MessageType": "ForceKeepAlive", "MessageId": "00ff", "Data": 60}"#) == nil)
        #expect(try command(#"{"MessageType": "KeepAlive", "MessageId": "00fe"}"#) == nil)
        #expect(try command(#"{"MessageType": "UserDataChanged", "Data": {"UserId": "a1b2c3", "UserDataList": []}}"#) == nil)
    }
}
