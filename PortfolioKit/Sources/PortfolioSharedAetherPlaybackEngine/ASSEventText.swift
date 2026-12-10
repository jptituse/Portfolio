import Foundation
import SwiftUI

/// The words of raw ASS event lines (`ReadOrder,Layer,Style,…,Text`), as AetherEngine hands them over
/// (`LoadOptions.preserveASSMarkup`), for drawing them as text in a caption style where libass doesn't
/// draw them (`ASSRenderer`).
///
/// Their tags (`{…}`) are left out, but for bold, italic, underlining and striking through, and where a
/// line asks to be (`\an`, `\a`). So is what a line draws in drawing mode (`{\p1}` until `{\p0}`): its text
/// spells a shape's path (`m 0 0 l 100 0 100 50`), as a fansub draws a sign's background or a mask, and
/// isn't words. `\N` and `\n` break the line, and `\h` is a space that doesn't.
enum ASSEventText {
    /// A cue's words, from each of its event lines, one under another, and whether its first line asks
    /// to be at the top of the picture; nil when it has none, such as a cue that only draws.
    static func text(of cue: String) -> (text: AttributedString, isAtTop: Bool)? {
        let lines = cue.split(separator: "\n").compactMap { line in
            body(of: line).map(parse) ?? trimmed(AttributedString(String(line))).map { ($0, false) }
        }
        guard let first = lines.first else { return nil }
        var text = first.text
        for line in lines.dropFirst() {
            text += AttributedString("\n")
            text += line.text
        }
        return (text, first.isAtTop)
    }

    /// The text field of `line`, if it's an event line: nine fields, the first its ReadOrder, a number.
    static func body(of line: Substring) -> Substring? {
        fields(of: line)?[8]
    }

    /// The Effect field of `line`, if it's an event line.
    static func effect(of line: Substring) -> Substring? {
        fields(of: line)?[7]
    }

    private static func fields(of line: Substring) -> [Substring]? {
        let fields = line.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false)
        guard fields.count == 9, Int(fields[0]) != nil else { return nil }
        return fields
    }

    /// How long AetherEngine shows a cue whose packet says it lasts no time (`endOffset = 5.0` in its
    /// `SubtitleDecoder` and `EmbeddedSubtitleDecoder`, still in 7.81.0), as if it hadn't said.
    static let lengthAetherEngineGivesNoLength = 5.0

    /// Whether `line`, showing for `length` seconds, is a karaoke template's event AetherEngine shows for
    /// 5 s though it lasts no time (its block's `BlockDuration` is 0), which libass never draws, nor VLC: its Effect has the word `fx`, as
    /// Aegisub's karaoke templater marks every line it makes, and it lasts exactly 5 s. A song's template
    /// left a dozen copies of each lyric line lasting no time, with stray frames of a waveform, and shown
    /// for 5 s each, they covered the next lines, so the song overlapped itself until they ran out.
    ///
    /// AetherEngine says nothing of which lengths are its own, and its 5 s are an authored 5 s to the bit,
    /// so only a template's events are left out: a template times its events by syllables and frames, and
    /// one lasting exactly 5 s is rare, while a typed line can well last 5 s, Aegisub's length for a new
    /// line. Events that last no time in a typed line still show for 5 s. Take this out once AetherEngine
    /// reads no length on an ASS packet as none (AE#1254).
    static func isTemplateEventWithoutLength(_ line: Substring, lasting length: Double) -> Bool {
        guard abs(length - lengthAetherEngineGivesNoLength) < 0.0005, let effect = effect(of: line) else {
            return false
        }
        return effect.split { !$0.isLetter && !$0.isNumber }.contains { $0.lowercased() == "fx" }
    }

    /// How a stretch of an event's text is drawn.
    private struct Style: Equatable {
        var isBold = false
        var isItalic = false
        var isUnderlined = false
        var isStruckThrough = false
    }

    private static func parse(_ body: Substring) -> (text: AttributedString, isAtTop: Bool)? {
        var text = AttributedString()
        var pending = ""
        var style = Style()
        var isDrawing = false
        var alignment: Int?

        func flush() {
            guard !pending.isEmpty else { return }
            var part = AttributedString(pending)
            if style.isUnderlined { part.underlineStyle = .single }
            if style.isStruckThrough { part.strikethroughStyle = .single }
            if style.isBold || style.isItalic {
                part.inlinePresentationIntent = [style.isBold ? .stronglyEmphasized : [], style.isItalic ? .emphasized : []]
            }
            text += part
            pending = ""
        }

        var index = body.startIndex
        while index < body.endIndex {
            let character = body[index]
            if character == "{", let close = body[index...].firstIndex(of: "}") {
                var next = style
                for tag in body[body.index(after: index)..<close].split(separator: "\\") {
                    apply(tag.trimmingCharacters(in: .whitespaces)[...], to: &next, isDrawing: &isDrawing, alignment: &alignment)
                }
                if next != style {
                    flush()
                    style = next
                }
                index = body.index(after: close)
                continue
            }
            let following = body.index(after: index)
            if character == "\\", following < body.endIndex, "Nnh".contains(body[following]) {
                if !isDrawing { pending.append(body[following] == "h" ? "\u{00A0}" : "\n") }
                index = body.index(after: following)
                continue
            }
            if !isDrawing { pending.append(character) }
            index = following
        }
        flush()
        return trimmed(text).map { ($0, (7...9).contains(alignment ?? 2)) }
    }

    /// Applies one override tag (without its backslash). Only a line's first alignment counts, as in libass.
    private static func apply(_ tag: Substring, to style: inout Style, isDrawing: inout Bool, alignment: inout Int?) {
        if tag == "r" || (tag.hasPrefix("r") && !tag.hasPrefix("rnd")) {
            style = Style()
            isDrawing = false
        } else if let scale = number(in: tag, after: "p") {
            isDrawing = scale > 0
        } else if let value = number(in: tag, after: "an"), (1...9).contains(value) {
            alignment = alignment ?? value
        } else if let value = number(in: tag, after: "a") {
            // SubStation Alpha's: 1–3 along the bottom, 5–7 along the top, 9–11 across the middle.
            alignment = alignment ?? ((5...7).contains(value) ? 8 : (9...11).contains(value) ? 5 : 2)
        } else if let weight = number(in: tag, after: "b") {
            style.isBold = weight == 1 || weight >= 700
        } else if let value = number(in: tag, after: "i") {
            style.isItalic = value != 0
        } else if let value = number(in: tag, after: "u") {
            style.isUnderlined = value != 0
        } else if let value = number(in: tag, after: "s") {
            style.isStruckThrough = value != 0
        }
    }

    /// `tag` as `prefix` and digits alone, so `p1` reads while `pos(…)` and `pbo2` don't, nor `bord2` as
    /// bold, `blur3`, `be1`, `iclip(…)` or `shad2`.
    private static func number(in tag: Substring, after prefix: String) -> Int? {
        guard tag.hasPrefix(prefix) else { return nil }
        let digits = tag.dropFirst(prefix.count)
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(digits)
    }

    /// `text` without blank space at either end; nil when that's all it is.
    private static func trimmed(_ text: AttributedString) -> AttributedString? {
        var text = text
        while let first = text.characters.first, first.isWhitespace {
            text.removeSubrange(text.startIndex..<text.characters.index(after: text.startIndex))
        }
        while let last = text.characters.last, last.isWhitespace {
            text.removeSubrange(text.characters.index(before: text.endIndex)..<text.endIndex)
        }
        return text.characters.isEmpty ? nil : text
    }
}
