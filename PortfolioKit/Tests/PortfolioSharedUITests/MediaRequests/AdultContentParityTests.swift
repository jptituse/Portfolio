import Foundation
import Testing

@testable import PortfolioSharedUI

/// Portfolio's plugin decides adult content by the app's very lists (`AdultContent.cs` in
/// `PortfolioServer/`), so a title is hidden alike whichever checks it: these read its copy and compare.
struct AdultContentParityTests {
    /// The plugin's `AdultContent.cs`, from this file's place in the repository.
    static let pluginSource: String = {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent()  // MediaRequests
            .deletingLastPathComponent()  // PortfolioSharedUITests
            .deletingLastPathComponent()  // Tests
            .deletingLastPathComponent()  // PortfolioKit
            .deletingLastPathComponent()
        let file = root.appending(path: "PortfolioServer/Jellyfin.Plugin.Portfolio/Seerr/AdultContent.cs")
        return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    }()

    /// The strings of the plugin's list `name`, in its order: C#'s collection expression between
    /// `name =` and `];`, its comments left out.
    static func pluginList(_ name: String) -> [String] {
        guard let start = pluginSource.range(of: " \(name) =") else { return [] }
        let rest = pluginSource[start.upperBound...]
        guard let open = rest.firstIndex(of: "["), let close = rest.range(of: "];")?.lowerBound, open < close else { return [] }
        let body = rest[rest.index(after: open)..<close]
            .split(separator: "\n")
            .map { line in line.trimmingCharacters(in: .whitespaces).hasPrefix("//") ? "" : String(line) }
            .joined(separator: "\n")
        var strings: [String] = []
        var index = body.startIndex
        while index < body.endIndex {
            let isVerbatim = body[index] == "@"
            let quote = isVerbatim ? body.index(after: index) : index
            guard quote < body.endIndex, body[quote] == "\"" else {
                index = body.index(after: index)
                continue
            }
            var text = ""
            var cursor = body.index(after: quote)
            while cursor < body.endIndex {
                let character = body[cursor]
                if character == "\"" {
                    let next = body.index(after: cursor)
                    // A verbatim string writes a quote as two.
                    if isVerbatim, next < body.endIndex, body[next] == "\"" {
                        text.append("\"")
                        cursor = body.index(after: next)
                        continue
                    }
                    cursor = next
                    break
                }
                if character == "\\", !isVerbatim {
                    let next = body.index(after: cursor)
                    text.append(body[next])
                    cursor = body.index(after: next)
                    continue
                }
                text.append(character)
                cursor = body.index(after: cursor)
            }
            strings.append(text)
            index = cursor
        }
        return strings
    }

    @Test func readsThePluginsLists() {
        #expect(!Self.pluginSource.isEmpty)
        #expect(Self.pluginList("Keywords").first == #"\bsex\b"#)
    }

    @Test func hasMoonfinsKeywords() {
        #expect(Self.pluginList("Keywords") == AdultContent.keywords)
    }

    @Test func hasPortfoliosOwnWords() {
        #expect(Self.pluginList("Additions") == AdultContent.additions)
    }

    @Test func hasTMDbsKeywordsAndTheirExceptions() {
        #expect(Self.pluginList("TmdbKeywords") == AdultContent.tmdbKeywords)
        #expect(Set(Self.pluginList("TmdbKeywordExceptions")) == AdultContent.tmdbKeywordExceptions)
        #expect(Self.pluginList("TmdbKeywordExceptions").count == AdultContent.tmdbKeywordExceptions.count)
    }
}
