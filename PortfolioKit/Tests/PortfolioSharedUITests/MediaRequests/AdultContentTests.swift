import Testing

@testable import PortfolioSharedUI

/// Moonfin's rule for adult content among Seerr's titles: its keywords, word for word, matched in a
/// title's name and overview as Dart matches its regular expressions, whatever the case, some as whole
/// words; Portfolio's own keywords in many languages, matched in its original title too, whatever the
/// case, accents and width; and TMDb's keywords that mark a title adult content.
struct AdultContentTests {
    func matches(_ name: String, originalTitle: String? = nil, overview: String? = nil) -> Bool {
        AdultContent.matches(name: name, originalTitle: originalTitle, overview: overview)
    }

    @Test func hasMoonfinsKeywordsWordForWord() {
        #expect(AdultContent.keywords == [
            #"\bsex\b"#, "sexual", #"\bporn\b"#, "erotic", #"\bnude\b"#, "nudity",
            #"\bxxx\b"#, "adult film", "prostitute", "stripper", #"\bescort\b"#,
            "seduction", #"\baffair\b"#, "threesome", #"\borgy\b"#, "kinky",
            "fetish", #"\bbdsm\b"#, "dominatrix",
        ])
    }

    @Test func eachKeywordIsAWordOrPhraseWhoseOnlyRegularExpressionIsAWordBoundaryAtBothEndsOrNeither() {
        for keyword in AdultContent.keywords {
            let isWhole = keyword.hasPrefix(#"\b"#)
            #expect(isWhole == keyword.hasSuffix(#"\b"#), "\(keyword)")
            let letters = isWhole ? String(keyword.dropFirst(2).dropLast(2)) : keyword
            #expect(letters.allSatisfy { ("a"..."z").contains($0) || $0 == " " }, "\(keyword)")
        }
    }

    @Test func matchesAWholeWordOnlyAsAWholeWord() {
        #expect(matches("Sex Education"))
        #expect(matches("The Thomas Crown Affair"))
        #expect(matches("Sex and the City"))
        #expect(!matches("Sexy Beast"))
        #expect(!matches("Essex Boys"))
        #expect(!matches("Love Affairs"))
        #expect(!matches("Escorting"))
        // Portfolio's "porno" starts a word, but needn't end one.
        #expect(matches("Pornos"))
        #expect(!matches("Uporno"))
    }

    @Test func endsAWordAtAnythingButAnASCIILetterDigitOrUnderscoreAsDartDoes() {
        #expect(matches("Sex-Ed"))
        #expect(matches("Sex's Story"))
        #expect(matches("sex.com"))
        #expect(matches("(Sex)"))
        // A letter beyond ASCII isn't part of a word, as `\b` reads one without Unicode.
        #expect(matches("Sexé"))
        #expect(!matches("Sex2"))
        #expect(!matches("Sex_Ed"))
    }

    @Test func matchesTheRestInsideWordsToo() {
        #expect(matches("Asexual"))
        #expect(matches("Homoerotica"))
        #expect(matches("Strippers"))
        #expect(matches("Prostitutes and Thieves"))
        #expect(matches("An Adult Film Story"))
        #expect(matches("Adult Films"))
        // A phrase is matched as it's written, one space and all.
        #expect(!matches("Adult  Film"))
    }

    @Test func ignoresTheCaseOfASCIILettersOnly() {
        #expect(matches("NUDITY"))
        #expect(matches("xXx"))
        #expect(matches("BDSM"))
        // The Kelvin sign is "k" to Unicode, not to Dart's ASCII comparison.
        #expect(!matches("\u{212A}inky"))
    }

    @Test func readsTheOverviewAsWellAsTheName() {
        #expect(matches("Pretty Woman", overview: "A businessman hires an escort for a week."))
        #expect(matches("Unfaithful", overview: "A suburban wife's affair turns dangerous."))
        #expect(!matches("Arrival", overview: "A linguist works with the military to communicate with aliens."))
        #expect(!matches("Arrival", overview: nil))
    }

    @Test func joinsTheNameAndOverviewWithASpaceAsMoonfinDoesThenTheOriginalTitle() {
        #expect(AdultContent.text(name: "Arrival", overview: "Aliens land.") == "Arrival Aliens land.")
        #expect(AdultContent.text(name: "Arrival", overview: nil) == "Arrival ")
        #expect(AdultContent.text(name: "Spirited Away", originalTitle: "千と千尋の神隠し", overview: "A girl.") == "Spirited Away A girl. 千と千尋の神隠し")
        // So a phrase can run from one into the other.
        #expect(matches("The Adult", overview: "Film Club"))
        #expect(matches("Sex", overview: nil))
    }

    // MARK: Portfolio's own

    @Test func hasPortfoliosOwnKeywordsApartFromMoonfins() {
        #expect(Set(AdultContent.additions).isDisjoint(with: AdultContent.keywords))
        #expect(Set(AdultContent.additions).count == AdultContent.additions.count)
        for keyword in AdultContent.additions + AdultContent.tmdbKeywords {
            let letters = keyword.replacing(#"\b"#, with: "")
            // Lowercase, as they're matched whatever the case, and `\b` only beside a letter of a script
            // that spaces its words, where it means a word starts or ends.
            #expect(letters == letters.lowercased(), "\(keyword)")
            #expect(!letters.contains("\\"), "\(keyword)")
            if keyword.hasPrefix(#"\b"#) { #expect(letters.first.map(isLetterOfASpacedScript) == true, "\(keyword)") }
            if keyword.hasSuffix(#"\b"#) { #expect(letters.last.map(isLetterOfASpacedScript) == true, "\(keyword)") }
        }
        #expect(Set(AdultContent.tmdbKeywords).count == AdultContent.tmdbKeywords.count)
    }

    func isLetterOfASpacedScript(_ character: Character) -> Bool {
        guard character.isLetter, let scalar = character.unicodeScalars.first else { return false }
        return !(0x3040...0x30FF).contains(scalar.value) && !(0x4E00...0x9FFF).contains(scalar.value) && !(0x0E00...0x0E7F).contains(scalar.value)
    }

    @Test func hidesTheJapaneseEroticaTMDbFindsForAsobi() {
        // As TMDb lists them, in English, with their Japanese titles, which it spaces as Japanese is.
        #expect(matches("Hong Kong porno guide: Onna asobi no passport", originalTitle: "香港ポルノガイド　女遊びのパスポート", overview: "Nikkatsu Roman Porno"))
        #expect(matches("Joshi Gakusei: Shojo Asobi", originalTitle: "女子学生　処女遊び", overview: "Early pink film directed by Sôjirô Motoki."))
        #expect(matches("Pleasure Campus: Secret Games", originalTitle: "快楽学園　禁じられた遊び", overview: "A high school girl has a very very bad day. She is disciplined for disrupting class and sent to clean lab equipment. Feeling horny she uses a phallic looking test tube to pleasure herself."))
        // Moonfin's own words find this one.
        #expect(matches("Seifuku yurizoku: Warui asobi", originalTitle: "制服百合族 悪い遊び", overview: "The film depicts two girls who are wavering in their longing for the same sex."))
        // With no overview, nothing in its names gives it away.
        #expect(!matches("Joshidaisei: Môteru Utamaro asobi", originalTitle: "女子大生　モーテル歌麿遊び"))
    }

    @Test func leavesTheOtherAsobisAlone() {
        #expect(!matches("Asobi Asobase - workshop of fun -", originalTitle: "あそびあそばせ", overview: "During recess, Olivia, a foreign transfer student who doesn't know English, plays a game of \"look-the-other-way\" with Hanako Honda, a loud-mouthed airhead."))
        #expect(!matches("The Forbidden Play", originalTitle: "禁じられた遊び", overview: "A boy, after tragically losing his mother in an accident, performs a resurrection spell in the hope of reviving her. However, he ends up awakening something evil."))
        #expect(!matches("Playtime Never Ends", originalTitle: "遊びの時間は終らない", overview: "A serious-minded policeman plays the role of robber in a police training operation against bank robberies."))
        #expect(!matches("Girl Boss: Crazy Ball Game", originalTitle: "女番長 玉突き遊び", overview: "Released from reform school, the Girl Boss and her girl gang enter into conflict with another girl gang who are allied to the powerful Yakuza Boss."))
        #expect(!matches("Uzaki-chan Wants to Hang Out!", originalTitle: "宇崎ちゃんは遊びたい！", overview: "Shinichi Sakurai’s one wish is for a little peace and quiet. But Hana Uzaki — his boisterous, well-endowed underclassman — has other plans."))
        #expect(!matches("Dangerous Games", originalTitle: "女子学園　悪い遊び", overview: "Drama is afoot at Shirobara Middle School when the bold Henmi Ryoko transfers into Class A, 9th Grade."))
    }

    @Test func readsJapaneseInTheNameAsInTheOriginalTitle() {
        // TMDb lists a film with no English title by its Japanese one.
        #expect(matches("人妻の秘密"))
        #expect(matches("Danchizuma: Hirusagari no jōji", originalTitle: "団地妻 昼下りの情事"))
        #expect(matches("Chikan Densha"))
        #expect(matches("A former AV actress returns home.", overview: nil))
        #expect(matches("Gravure Idol Diary"))
        #expect(matches("Pornographic Films"))
    }

    @Test func leavesOutJapaneseWordsThatMeanOtherThingsToo() {
        #expect(!matches("The Idiot", originalTitle: "白痴"))
        #expect(!matches("Oppai Volleyball", originalTitle: "おっぱいバレー"))
        #expect(!matches("From Eroica with Love", originalTitle: "エロイカより愛をこめて"))
        #expect(!matches("The Naked General", originalTitle: "裸の大将"))
        #expect(!matches("Spirited Away", originalTitle: "千と千尋の神隠し"))
        #expect(!matches("Java Heat"))
        #expect(!matches("A Slav Actress"))
    }

    // MARK: Other languages

    @Test func readsEveryLanguageWhateverItsCaseAccentsAndWidth() {
        #expect(matches("Una película erótica española"))
        #expect(matches("Un film érotique"))
        #expect(matches("Ein Erotikfilm aus den Siebzigern"))
        #expect(matches("Clássico do cinema PORNÔ"))
        #expect(matches("Uma comédia sobre sexo e luxúria"))
        #expect(matches("Una commedia sexy all'italiana"))
        #expect(matches("Эротическая драма"))
        #expect(matches("Порнофильм"))
        #expect(matches("에로영화"))
        #expect(matches("한국 에로 영화"))
        #expect(matches("三級片"))
        #expect(matches("香港色情片"))
        #expect(matches("หนังอีโรติก"))
        #expect(matches("Phim khiêu dâm"))
        #expect(matches("Film bokep"))
        #expect(matches("סרט פורנו"))
        // Full width, as Japanese sets Latin letters.
        #expect(matches("人気ＡＶ女優の告白"))
    }

    @Test func startsAndEndsWordsInEveryScriptThatSpacesThem() {
        // "Stubborn", "sextet" and "hiccup" have them inside.
        #expect(!matches("Упорный"))
        #expect(!matches("Секстет"))
        #expect(!matches("سکسکه"))
        #expect(matches("Секс в большом городе"))
        // Han and kana aren't spaced, so they never make a word go on.
        #expect(matches("人気AV女優"))
        #expect(!matches("Brava女優"))
        // Nor do the Latin words run on: "Friday".
        #expect(!matches("Sexta-feira"))
        #expect(!matches("Erosion"))
    }

    @Test func leavesOutWordsThatMeanOtherThingsInOtherLanguagesToo() {
        // Naked, for adults, romantic, and Eroica.
        #expect(!matches("Nackt unter Wölfen"))
        #expect(!matches("La maja desnuda"))
        #expect(!matches("Una serie de animación para adultos."))
        #expect(!matches("Мультфильм для взрослых"))
        #expect(!matches("Ερωτική κομεντί"))
        #expect(!matches("에로이카"))
        #expect(!matches("成人礼"))
    }

    @Test func foldsCaseAccentsAndWidth() {
        #expect(AdultContent.folded("Érotique") == "erotique")
        #expect(AdultContent.folded("ＡＶ女優") == "av女優")
        #expect(AdultContent.folded("ポルノ") == "ポルノ")
    }

    // MARK: TMDb's keywords

    @Test func marksWhatTMDbTagsAsEroticaOrPorn() {
        for keyword in ["erotic movie", "erotic thriller", "Erotica", "softcore", "pinku eiga", "roman porno", "pornography", "porn star", "hentai", "ecchi", "sexploitation", "adult film", "gravure idol", "bdsm"] {
            #expect(AdultContent.marksAdultContent(["time travel", keyword]), "\(keyword)")
        }
    }

    @Test func leavesAloneWhatTMDbTagsMainstreamFilmsWith() {
        for keyword in ["female nudity", "sex", "extramarital affair", "prostitution", "sex comedy", "foot fetish", "homoeroticism", "seduction", "torture porn", "revenge porn", "child pornography"] {
            #expect(!AdultContent.marksAdultContent([keyword]), "\(keyword)")
        }
        #expect(!AdultContent.marksAdultContent([]))
    }
}
