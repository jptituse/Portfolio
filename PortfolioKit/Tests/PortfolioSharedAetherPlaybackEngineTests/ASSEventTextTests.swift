import AetherEngine
import Foundation
import SwiftUI
import Testing

@testable import PortfolioSharedAetherPlaybackEngine

@MainActor
struct ASSEventTextTests {
    /// A raw event line as AetherEngine hands it over: ReadOrder, Layer, Style, Name, margins, Effect, Text.
    func event(_ text: String) -> String {
        "0,0,Default,,0,0,0,,\(text)"
    }

    func words(_ cue: String) -> String? {
        ASSEventText.text(of: cue).map { String($0.text.characters) }
    }

    @Test func leavesOutTheTagsAndBreaksTheLines() {
        #expect(words(event("{\\fad(200,200)\\blur3}Where are we going?\\NTo the sea.")) == "Where are we going?\nTo the sea.")
        #expect(words(event("Fifty,\\hthousand")) == "Fifty,\u{00A0}thousand")
    }

    @Test func leavesOutWhatItDraws() {
        // A sign's mask, as a file had it, and the user's line of numbers.
        #expect(words(event("{\\an7\\pos(0,0)\\p1\\c&H000000&}m 90 1040 l 100 1040 110 1040 120 1040")) == nil)
        #expect(words(event("{\\p1}m 0 0 l 10 0 10 10 0 10{\\p0}The Sign")) == "The Sign")
        #expect(words(event("{\\p2}m 0 0 l 10 0{\\r}After")) == "After")
    }

    @Test func doesNotTakeTagsThatOnlyLookLikeDrawing() {
        #expect(words(event("{\\pos(320,50)\\pbo2}Signpost")) == "Signpost")
        #expect(words(event("{\\bord2\\be1\\shad2\\iclip(0,0,10,10)}Plain")) == "Plain")
    }

    @Test func keepsBoldItalicAndWhereItAsks() throws {
        let line = try #require(ASSEventText.text(of: event("{\\an8}{\\b1}Loud{\\b0} and {\\i1}quiet")))

        #expect(line.isAtTop)
        let runs = line.text.runs.map { (String(line.text[$0.range].characters), $0.inlinePresentationIntent) }
        #expect(runs.map(\.0) == ["Loud", " and ", "quiet"])
        #expect(runs.map(\.1) == [.stronglyEmphasized, nil, .emphasized])
        #expect(ASSEventText.text(of: event("{\\a6}Top, as SubStation Alpha asks"))?.isAtTop == true)
        #expect(ASSEventText.text(of: event("Bottom"))?.isAtTop == false)
    }

    @Test func joinsEachLineOfACue() {
        #expect(words([event("First"), event("{\\p1}m 0 0 l 1 1"), event("Second")].joined(separator: "\n")) == "First\nSecond")
    }

    @Test func drawsTheWordsOfAnASSTracksCues() {
        let cue = SubtitleCue(id: 1, startTime: 0, endTime: 5, body: .text(event("{\\i1}Hello")))

        guard case .text(let text) = SubtitlesViewModel.line(for: cue, keepingColors: false, isASS: true)?.content else {
            Issue.record("No text")
            return
        }
        #expect(String(text.characters) == "Hello")
        guard case .text(let other) = SubtitlesViewModel.line(for: cue, keepingColors: false)?.content else {
            Issue.record("No text")
            return
        }
        // Another codec's text is as it comes.
        #expect(String(other.characters) == event("{\\i1}Hello"))
    }

    // A karaoke template's line, as Aegisub's templater marks the lines it makes.
    let templateLine: Substring = "12,5,OPStyle,,0,0,0,fx,{\\an5\\pos(392,997)}So reach your hands out"

    @Test func readsAnEventsEffect() {
        #expect(ASSEventText.effect(of: templateLine) == "fx")
        #expect(ASSEventText.effect(of: Substring(event("Hello"))) == "")
        #expect(ASSEventText.effect(of: "Not an event, line") == nil)
    }

    @Test func takesATemplatesEventLastingAetherEnginesFiveSecondsAsLastingNoTime() {
        #expect(ASSEventText.isTemplateEventWithoutLength(templateLine, lasting: 5))
        // As AetherEngine's end less its start come out.
        #expect(ASSEventText.isTemplateEventWithoutLength(templateLine, lasting: 127.44 - 122.44))
        #expect(ASSEventText.isTemplateEventWithoutLength("3,0,Song,,0,0,0,Effector [Fx],{\\p1}m 0 0 l 1 1", lasting: 5))
    }

    @Test func leavesTheRestAsTheyLast() {
        #expect(!ASSEventText.isTemplateEventWithoutLength(templateLine, lasting: 1.21))
        #expect(!ASSEventText.isTemplateEventWithoutLength(templateLine, lasting: 5.01))
        // A typed line lasting 5 s, Aegisub's length for a new line.
        #expect(!ASSEventText.isTemplateEventWithoutLength(Substring(event("Where are we going?")), lasting: 5))
        #expect(!ASSEventText.isTemplateEventWithoutLength("4,0,Default,,0,0,0,fxgroup,Hello", lasting: 5))
        #expect(!ASSEventText.isTemplateEventWithoutLength("Not an event, fx", lasting: 5))
    }

    @Test func leavesOutATemplatesEventLastingNoTimeFromTheWords() {
        let cue = SubtitleCue(id: 1, startTime: 122.44, endTime: 127.44, body: .text(String(templateLine)))
        let both = SubtitleCue(id: 2, startTime: 0, endTime: 5, body: .text([String(templateLine), event("Hello")].joined(separator: "\n")))

        #expect(SubtitlesViewModel.line(for: cue, keepingColors: false, isASS: true) == nil)
        guard case .text(let text) = SubtitlesViewModel.line(for: both, keepingColors: false, isASS: true)?.content else {
            Issue.record("No text")
            return
        }
        #expect(String(text.characters) == "Hello")
    }
}
