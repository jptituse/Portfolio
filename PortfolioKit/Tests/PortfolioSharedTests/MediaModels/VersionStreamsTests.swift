import Testing

@testable import PortfolioShared

/// A version's streams before and after the server adds subtitles beside it, which it lists first, so
/// the media's own streams move along (#75).
struct VersionStreamsTests {
    let before = VersionStreams(streams: [
        .init(index: 0, kind: .subtitle, isExternal: true, path: "/m/Film.eng.srt", language: "eng"),
        .init(index: 1, kind: .video),
        .init(index: 2, kind: .audio, language: "eng"),
        .init(index: 3, kind: .audio, language: "jpn"),
        .init(index: 4, kind: .subtitle, language: "eng"),
    ])

    /// With French subtitles added after the English ones beside it.
    let after = VersionStreams(streams: [
        .init(index: 0, kind: .subtitle, isExternal: true, path: "/m/Film.eng.srt", language: "eng"),
        .init(index: 1, kind: .subtitle, isExternal: true, path: "/m/Film.fre.srt", language: "fre"),
        .init(index: 2, kind: .video),
        .init(index: 3, kind: .audio, language: "eng"),
        .init(index: 4, kind: .audio, language: "jpn"),
        .init(index: 5, kind: .subtitle, language: "eng"),
    ])

    @Test func findsTheSubtitlesAdded() {
        #expect(after.subtitleFilesAdded(since: before).map(\.index) == [1])
        #expect(before.subtitleFilesAdded(since: before).isEmpty)
    }

    @Test func numbersEachStreamAsTheServerDoesNow() {
        // The media's own, by their place among its streams.
        #expect(after.index(of: 3, in: before) == 4)
        #expect(after.index(of: 4, in: before) == 5)
        // A file beside it, by its path.
        #expect(after.index(of: 0, in: before) == 0)
        // One it never had.
        #expect(after.index(of: 9, in: before) == nil)
    }

    @Test func aFileGoneIsNumberedNothing() {
        let gone = VersionStreams(streams: before.streams.filter { !$0.isExternal })
        #expect(gone.index(of: 0, in: before) == nil)
    }
}
