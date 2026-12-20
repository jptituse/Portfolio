import Foundation

/// Moonfin's rule for adult content among Seerr's titles (`SeerrDiscoverViewModel.isNsfw`, in
/// Moonfin-Client/Moonfin-Core's `lib/data/viewmodels/seerr_discover_view_model.dart`), with more words
/// of Portfolio's own, in any language: a title whose name and overview, joined by a space as Moonfin
/// joins them, and its original title, has one of its keywords. And beside the words, TMDb's keywords
/// for a title, which it tags each with whatever language it's in (`marksAdultContent(_:)`). The titles
/// beyond the server that either marks are left out while the profile hides adult content
/// (`MovieRequests.withoutAdultContent(_:)`). What TMDb marks adult, Moonfin's other test, is left out
/// wherever Seerr's titles are read, whatever the setting.
///
/// Moonfin's keywords are its regular expressions, word for word, matched as Dart matches them with
/// `caseSensitive: false`: whatever the case of ASCII letters, and with `\b` where a word must start or
/// end, a word being ASCII letters, digits and underscores. So "sex" matches "Sex Education" but neither
/// "Sexy Beast" nor "Essex", and "affair" matches "The Thomas Crown Affair" but not "Love Affairs", while
/// those without `\b` match inside words too: "sexual" in "Asexual", "erotic" in "Homoerotic". Each word
/// here is a word or phrase, with `\b` at one end, both or neither, and only beside an ASCII letter, so
/// its letters are searched for rather than handed to a regular expression engine: Swift's `Regex` took
/// about a millisecond a title, and Search and Discover read each title's again as they're drawn.
/// Portfolio's are matched in the text folded (`folded(_:)`), whatever its case, accents and width;
/// Japanese, Chinese and Thai don't space their words, so theirs have no `\b`.
///
/// Portfolio's plugin checks titles by these very lists (`Seerr/AdultContent.cs` in `PortfolioServer/`,
/// through `MovieRequests+ServerChecks.swift`), and `AdultContentParityTests` that they stay alike: change
/// one and change the other.
enum AdultContent {
    /// Moonfin's keywords (`_nsfwKeywords`), as it writes them. Which words are on it is the owner's call.
    static let keywords = [
        #"\bsex\b"#, "sexual", #"\bporn\b"#, "erotic", #"\bnude\b"#, "nudity",
        #"\bxxx\b"#, "adult film", "prostitute", "stripper", #"\bescort\b"#,
        "seduction", #"\baffair\b"#, "threesome", #"\borgy\b"#, "kinky",
        "fetish", #"\bbdsm\b"#, "dominatrix",
    ]

    /// Portfolio's own keywords, beyond Moonfin's, in any language: the owner asked for more once
    /// Japanese pink films and Nikkatsu's Roman Porno showed in Search for "Asobi", which TMDb doesn't
    /// mark adult, and then for the same in every other language. Which words, the owner's to change.
    ///
    /// They're matched in the name, overview and original title (`MediaItem.originalTitle`) folded alike
    /// (`folded(_:)`): whatever the case, accents and width, so "Érotique", "PORNÔ" and "ＡＶ女優" are
    /// "erotique", "porno" and "av女優". TMDb lists a title by its name in the language Portfolio shows
    /// in where it has one, else by its own, and gives its own beside it, as 香港ポルノガイド for "Hong
    /// Kong porno guide", so a title's own words are read whatever language it's in.
    ///
    /// Each is a word for porn, erotic and adult films, sex, nudity, lust or lewdness that other titles
    /// rarely use, some of them, as Japanese, for the affairs, molesters and housewives their titles are
    /// about. Words that mean other things too are left out: Japanese 痴 alone (Kurosawa's 白痴, The
    /// Idiot), 処女 (処女作, a debut), 乳 (牛乳, milk), エロ (エロイカ, Eroica), 変態 (a metamorphosis), 裸
    /// (裸の大将) and おっぱい (おっぱいバレー, a comedy), and Korean 에로 alone for the same Eroica; Chinese
    /// 成人 (coming of age) and 奸 (a traitor) alone, and 春宫 (the crown prince's palace); Greek ερωτικός,
    /// which is romantic too; "for adults" in any language ("para adultos", "для взрослых"), which
    /// describes cartoons; and "naked" (nackt, desnudo, обнажённый), as Moonfin has "nude" but not it,
    /// which would hide Nackt unter Wölfen. Some still hide titles that aren't adult content: ポルノ the
    /// band Porno Graffitti's concert films, and 人妻, 不倫, 情事, 불륜 and 偷情 some dramas.
    static let additions = [
        // English, much of it what TMDb's overviews call Japanese erotica and adult video, and romanized
        // Japanese.
        #"\bporno"#, "pink film", "pink eiga", #"\bpinku"#, "softcore", "sexploitation", "adult movie",
        #"\bhentai\b"#, #"\bjav\b"#, "adult video", #"\bav actress"#, #"\bav idol"#, #"\bgravure\b"#,
        #"\bhorny\b"#, #"\bchikan\b"#, #"\bhitozuma\b"#, "danchizuma", #"\bjukujo\b"#,
        // In Latin letters: erotic in most of them (erótico, érotique, Erotik, erotyczny, erotisk); then
        // Spanish and Portuguese, French, Italian, German, Swedish, Polish, Turkish and Indonesian,
        // Indonesian and Malay, Tagalog, and Vietnamese.
        #"\berot"#, #"\bsexfilm"#,
        #"\bsexo\b"#, "lujuria", "luxúria", "nudez", "filme adulto", "cine adulto", #"\bdestape\b"#,
        #"\bsexe\b"#, "luxure", "nudité", #"\bfilm x\b"#,
        #"\bsesso\b"#, "lussuria", "nudità", "commedia sexy",
        "erwachsenenfilm", "wollust", #"\bunzucht"#,
        #"\bporr\b"#, #"\bporrfilm"#,
        #"\bseks\b"#,
        #"\bbokep\b"#, #"\bmesum\b"#, #"\bsyahwat\b"#, #"\bbirahi\b"#,
        #"\bkantot"#, "libog", #"\bpokpok\b"#,
        #"\bkhiêu dâm\b"#, #"\bdâm dục\b"#, "phim người lớn",
        // Japanese.
        "ポルノ", "ピンク映画", "成人映画", "アダルトビデオ", "アダルト映画", #"\bav女優"#,
        "人妻", "団地妻", "熟女", "痴漢", "痴女", "痴態", "淫", "姦", "凌辱", "陵辱",
        "官能", "愛欲", "肉欲", "情欲", "欲情", "発情", "好色", "性欲", "性交", "性感",
        "巨乳", "爆乳", "セックス", "ヌード", "エロス", "エロティ", "エロチ",
        "緊縛", "乱交", "不倫", "情事", "フェチ", "中出し", "潮吹き", "盗撮", "グラビア",
        // Chinese, simplified and traditional, beyond what it shares with Japanese (淫, 姦, 情欲, 肉欲).
        "色情", "情色", "三级片", "三級片", "成人电影", "成人電影", "成人片", "成人影片", #"\bav女优"#,
        "色欲", "色慾", "情慾", "肉慾", "性爱", "性愛", "做爱", "做愛", "裸体", "裸體", "偷情",
        "艳情", "艷情", "强奸",
        // Korean.
        "포르노", "에로틱", "에로티", "에로스", "에로 영화", "에로영화", "섹스", "성인영화", "성인 영화",
        "야동", "음란", "음탕", "관능", "정욕", "욕정", "색정", "불륜", "누드",
        // Thai.
        "หนังโป๊", "หนังผู้ใหญ่", "อีโรติก", "เซ็กส์", "เซ็กซ์", "กามารมณ์", "ราคะ", "นู้ด", "ร่วมรัก",
        // Russian, Ukrainian and others in Cyrillic, and Greek.
        #"\bпорн"#, #"\bэрот"#, #"\bеротик"#, #"\bсекс\b"#, "сексуальн", "похоть", "разврат",
        #"\bπορν"#, #"\bσεξ\b"#,
        // Hindi, Arabic, Persian and Hebrew.
        "सेक्स", "कामुक", "अश्लील", "إباحي", #"\bسکس\b"#, #"\bپورن"#, "פורנו", "ארוטי",
    ]

    /// TMDb's keywords that mark a title adult content, as parts of their names, folded as Portfolio's
    /// words are (`marksAdultContent(_:)`): the kinds of film that are erotica or pornography, as TMDb
    /// tags them, rather than what a film is about. So "erotic movie", "erotic thriller", "softcore",
    /// "pinku eiga", "roman porno", "pornography", "hentai" and "ecchi" do, as do "porn star" and "porn
    /// industry", which Moonfin's words in an overview would catch too, while "female nudity", "sex",
    /// "extramarital affair", "prostitution", "foot fetish" and "sex comedy", which TMDb tags many
    /// mainstream films with, don't. Which, the owner's to change.
    static let tmdbKeywords = [
        #"\bporn"#, #"\berot"#, "softcore", "sexploitation", "nunsploitation",
        #"\bpinku"#, "pink film", "pink eiga", "ero guro", "eroguro", #"\bhentai\b"#, #"\becchi\b"#,
        "adult film", "adult movie", "adult video", "adult entertainment", #"\bav idol"#, #"\bav actress"#,
        #"\bgravure"#, #"\bjav\b"#, #"\bnudie\b"#, "stag film", "skin flick", "sex film", #"\bbdsm\b"#,
    ]

    /// TMDb's keywords that name porn but aren't about sex, or are about a crime: they mark nothing.
    static let tmdbKeywordExceptions: Set<String> = [
        "torture porn", "revenge porn", "food porn", "ruin porn", "trauma porn", "poverty porn", "disaster porn",
        "war porn", "child pornography",
    ]

    /// What's matched of a title: its name and overview, joined by a space, as Moonfin joins them, then
    /// its original title, if it has one.
    static func text(name: String, originalTitle: String? = nil, overview: String?) -> String {
        let text = "\(name) \(overview ?? "")"
        return originalTitle.map { "\(text) \($0)" } ?? text
    }

    /// Whether `text`, a title's (`text(name:overview:)`), has one of the keywords: Moonfin's as it reads
    /// them, Portfolio's in it folded (`folded(_:)`).
    static func matches(_ text: String) -> Bool {
        let letters = text.utf8.map(lowercased)
        if moonfinWords.contains(where: { $0.isFound(in: letters) }) { return true }
        let foldedLetters = Array(folded(text).utf8)
        return portfolioWords.contains { $0.isFound(in: foldedLetters) }
    }

    /// Whether a title with this name, original title and overview has one of the keywords.
    static func matches(name: String, originalTitle: String? = nil, overview: String?) -> Bool {
        matches(text(name: name, originalTitle: originalTitle, overview: overview))
    }

    /// Whether any of `keywords`, the names of TMDb's keywords for a title, marks it adult content
    /// (`tmdbKeywords`), leaving out those that don't (`tmdbKeywordExceptions`).
    static func marksAdultContent(_ keywords: [String]) -> Bool {
        keywords.contains { keyword in
            let name = folded(keyword)
            guard !tmdbKeywordExceptions.contains(name) else { return false }
            let letters = Array(name.utf8)
            return tmdbKeywordWords.contains { $0.isFound(in: letters) }
        }
    }

    /// `text` whatever its case, accents and width, as Portfolio's words are matched in it: "Érotique" as
    /// "erotique", "ＡＶ" as "av". Kana, Hangul, Chinese, Thai and the like stay as they are.
    static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Moonfin's keywords, as they're searched for.
    private static let moonfinWords = keywords.map { Word($0) }
    /// Portfolio's, folded, as they're searched for.
    private static let portfolioWords = additions.map { Word(folded($0), boundary: .spacedScripts) }
    /// TMDb's keywords that mark adult content, folded, as they're searched for.
    private static let tmdbKeywordWords = tmdbKeywords.map { Word(folded($0), boundary: .spacedScripts) }

    /// A keyword: its letters, as UTF-8, and whether a word must start or end at either end (`\b`).
    private struct Word {
        /// How `\b` reads a word.
        enum Boundary {
            /// As Dart's `RegExp` does without Unicode: a word is ASCII letters, digits and underscores,
            /// for Moonfin's keywords.
            case ascii
            /// Any letters, digits and marks of a script that spaces its words, for Portfolio's: so
            /// "\bпорн" doesn't match inside "упорный" (stubborn). Han, kana, Thai, Lao, Khmer and
            /// Burmese don't space their words, so they're never part of one, and "\bav女優" matches in
            /// "人気av女優".
            case spacedScripts
        }

        let letters: [UInt8]
        let startsWord: Bool
        let endsWord: Bool
        let boundary: Boundary

        init(_ keyword: String, boundary: Boundary = .ascii) {
            let mark = #"\b"#
            startsWord = keyword.hasPrefix(mark)
            endsWord = keyword.hasSuffix(mark)
            letters = Array(keyword.dropFirst(startsWord ? mark.count : 0).dropLast(endsWord ? mark.count : 0).utf8)
            self.boundary = boundary
        }

        /// Whether it's in `text`, UTF-8 as its words are (lowercased, or folded), where a word starts
        /// or ends if it must. Searched for with the C library's `memmem`, which is as quick in a Debug
        /// build as in a Release one: Swift's own loop over the bytes, unoptimized, took 7 ms a title on a
        /// Mac, and Home checks every suggestion from Seerr on the main thread as its rows load (measured
        /// on an iPhone, where it was most of the main thread's time in each hang while Home scrolled).
        func isFound(in text: [UInt8]) -> Bool {
            guard !letters.isEmpty, text.count >= letters.count else { return false }
            return text.withUnsafeBufferPointer { haystack in
                letters.withUnsafeBufferPointer { needle in
                    guard let base = haystack.baseAddress, let word = needle.baseAddress else { return false }
                    var start = 0
                    while start <= haystack.count - needle.count,
                          let found = memmem(base + start, haystack.count - start, word, needle.count) {
                        let index = base.distance(to: found.assumingMemoryBound(to: UInt8.self))
                        let end = index + needle.count
                        if !(startsWord && index > 0 && isInWord(text, before: index)),
                           !(endsWord && end < text.count && isInWord(text, at: end)) {
                            return true
                        }
                        start = index + 1
                    }
                    return false
                }
            }
        }

        /// Whether the character ending just before `index` is part of a word.
        private func isInWord(_ text: [UInt8], before index: Int) -> Bool {
            switch boundary {
            case .ascii: return AdultContent.isWordCharacter(text[index - 1])
            case .spacedScripts:
                var start = index - 1
                while start > 0, text[start] & 0b1100_0000 == 0b1000_0000 { start -= 1 }
                return AdultContent.isWordScalar(text[start..<index])
            }
        }

        /// Whether the character starting at `index` is part of a word.
        private func isInWord(_ text: [UInt8], at index: Int) -> Bool {
            switch boundary {
            case .ascii: return AdultContent.isWordCharacter(text[index])
            case .spacedScripts:
                var end = index + 1
                while end < text.count, text[end] & 0b1100_0000 == 0b1000_0000 { end += 1 }
                return AdultContent.isWordScalar(text[index..<end])
            }
        }
    }

    /// An ASCII capital as its small letter, as Dart compares letters ignoring case; anything else, such
    /// as a byte of a letter beyond ASCII, as it is.
    private static func lowercased(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte + 32 : byte
    }

    /// Whether `byte` is part of a word, as `\b` reads one without Unicode: an ASCII letter, digit or
    /// underscore.
    private static func isWordCharacter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: "_")
    }

    /// Whether the character `bytes` encode is part of a word in a script that spaces its words: a
    /// letter, digit or mark, but not Han, kana, Thai, Lao, Khmer or Burmese, which don't.
    private static func isWordScalar(_ bytes: ArraySlice<UInt8>) -> Bool {
        if bytes.count == 1, let byte = bytes.first { return isWordCharacter(byte) }
        guard let scalar = String(decoding: bytes, as: UTF8.self).unicodeScalars.first else { return false }
        if isUnspaced(scalar) { return false }
        let properties = scalar.properties
        return properties.isAlphabetic || properties.numericType != nil || properties.generalCategory == .nonspacingMark
            || properties.generalCategory == .spacingMark
    }

    /// Whether `scalar` is of a script that doesn't space its words: Han, kana, Thai, Lao, Khmer or
    /// Burmese.
    static func isUnspaced(_ scalar: Unicode.Scalar) -> Bool {
        unspacedScripts.contains { $0.contains(scalar.value) }
    }

    /// Han, kana, Thai, Lao, Khmer and Burmese, whose words aren't spaced.
    private static let unspacedScripts: [ClosedRange<UInt32>] = [
        0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3005...0x3007, 0x3040...0x30FF, 0x31F0...0x31FF,
        0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xFF66...0xFF9F, 0x20000...0x3FFFF,
    ]
}
