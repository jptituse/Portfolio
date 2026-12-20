using System.Globalization;
using System.Text;

namespace Jellyfin.Plugin.Portfolio.Seerr;

/// <summary>
/// Portfolio's rule for adult content among Seerr's titles, as the app has it (<c>AdultContent</c> in
/// PortfolioSharedUI, which this follows word for word): a title whose name and overview, joined by a space, and
/// its original title, have one of Moonfin's keywords (its <c>SeerrDiscoverViewModel.isNsfw</c>), or one of
/// Portfolio's own in any language; or that TMDb tags with a keyword naming a kind of erotica or porn.
/// </summary>
/// <remarks>
/// <para>
/// The lists are the app's, word for word, and a test of the app's checks they stay so
/// (<c>AdultContentParityTests</c>): change one and change the other. Which words are on them is the owner's
/// call.
/// </para>
/// <para>
/// Moonfin's keywords are matched as Dart matches them with <c>caseSensitive: false</c>: whatever the case of
/// ASCII letters, with <c>\b</c> where a word must start or end, a word being ASCII letters, digits and
/// underscores. Portfolio's, and TMDb's keywords, are matched in the text folded (<see cref="Folded"/>), with a
/// word being any letters, digits and marks of a script that spaces its words: Han, kana, Thai, Lao, Khmer and
/// Burmese are never part of one.
/// </para>
/// </remarks>
internal static class AdultContent
{
    /// <summary>Moonfin's keywords (<c>_nsfwKeywords</c>), as it writes them.</summary>
    internal static readonly string[] Keywords =
    [
        @"\bsex\b", "sexual", @"\bporn\b", "erotic", @"\bnude\b", "nudity",
        @"\bxxx\b", "adult film", "prostitute", "stripper", @"\bescort\b",
        "seduction", @"\baffair\b", "threesome", @"\borgy\b", "kinky",
        "fetish", @"\bbdsm\b", "dominatrix",
    ];

    /// <summary>Portfolio's own keywords, beyond Moonfin's, in any language, matched in the text folded.</summary>
    internal static readonly string[] Additions =
    [
        // English, much of it what TMDb's overviews call Japanese erotica and adult video, and romanized
        // Japanese.
        @"\bporno", "pink film", "pink eiga", @"\bpinku", "softcore", "sexploitation", "adult movie",
        @"\bhentai\b", @"\bjav\b", "adult video", @"\bav actress", @"\bav idol", @"\bgravure\b",
        @"\bhorny\b", @"\bchikan\b", @"\bhitozuma\b", "danchizuma", @"\bjukujo\b",
        // In Latin letters: erotic in most of them (erótico, érotique, Erotik, erotyczny, erotisk); then
        // Spanish and Portuguese, French, Italian, German, Swedish, Polish, Turkish and Indonesian,
        // Indonesian and Malay, Tagalog, and Vietnamese.
        @"\berot", @"\bsexfilm",
        @"\bsexo\b", "lujuria", "luxúria", "nudez", "filme adulto", "cine adulto", @"\bdestape\b",
        @"\bsexe\b", "luxure", "nudité", @"\bfilm x\b",
        @"\bsesso\b", "lussuria", "nudità", "commedia sexy",
        "erwachsenenfilm", "wollust", @"\bunzucht",
        @"\bporr\b", @"\bporrfilm",
        @"\bseks\b",
        @"\bbokep\b", @"\bmesum\b", @"\bsyahwat\b", @"\bbirahi\b",
        @"\bkantot", "libog", @"\bpokpok\b",
        @"\bkhiêu dâm\b", @"\bdâm dục\b", "phim người lớn",
        // Japanese.
        "ポルノ", "ピンク映画", "成人映画", "アダルトビデオ", "アダルト映画", @"\bav女優",
        "人妻", "団地妻", "熟女", "痴漢", "痴女", "痴態", "淫", "姦", "凌辱", "陵辱",
        "官能", "愛欲", "肉欲", "情欲", "欲情", "発情", "好色", "性欲", "性交", "性感",
        "巨乳", "爆乳", "セックス", "ヌード", "エロス", "エロティ", "エロチ",
        "緊縛", "乱交", "不倫", "情事", "フェチ", "中出し", "潮吹き", "盗撮", "グラビア",
        // Chinese, simplified and traditional, beyond what it shares with Japanese (淫, 姦, 情欲, 肉欲).
        "色情", "情色", "三级片", "三級片", "成人电影", "成人電影", "成人片", "成人影片", @"\bav女优",
        "色欲", "色慾", "情慾", "肉慾", "性爱", "性愛", "做爱", "做愛", "裸体", "裸體", "偷情",
        "艳情", "艷情", "强奸",
        // Korean.
        "포르노", "에로틱", "에로티", "에로스", "에로 영화", "에로영화", "섹스", "성인영화", "성인 영화",
        "야동", "음란", "음탕", "관능", "정욕", "욕정", "색정", "불륜", "누드",
        // Thai.
        "หนังโป๊", "หนังผู้ใหญ่", "อีโรติก", "เซ็กส์", "เซ็กซ์", "กามารมณ์", "ราคะ", "นู้ด", "ร่วมรัก",
        // Russian, Ukrainian and others in Cyrillic, and Greek.
        @"\bпорн", @"\bэрот", @"\bеротик", @"\bсекс\b", "сексуальн", "похоть", "разврат",
        @"\bπορν", @"\bσεξ\b",
        // Hindi, Arabic, Persian and Hebrew.
        "सेक्स", "कामुक", "अश्लील", "إباحي", @"\bسکس\b", @"\bپورن", "פורנו", "ארוטי",
    ];

    /// <summary>TMDb's keywords that mark a title adult content, as parts of their names, folded: the kinds of
    /// film that are erotica or pornography, rather than what a film is about.</summary>
    internal static readonly string[] TmdbKeywords =
    [
        @"\bporn", @"\berot", "softcore", "sexploitation", "nunsploitation",
        @"\bpinku", "pink film", "pink eiga", "ero guro", "eroguro", @"\bhentai\b", @"\becchi\b",
        "adult film", "adult movie", "adult video", "adult entertainment", @"\bav idol", @"\bav actress",
        @"\bgravure", @"\bjav\b", @"\bnudie\b", "stag film", "skin flick", "sex film", @"\bbdsm\b",
    ];

    /// <summary>TMDb's keywords that name porn but aren't about sex, or are about a crime: they mark
    /// nothing.</summary>
    internal static readonly HashSet<string> TmdbKeywordExceptions =
    [
        "torture porn", "revenge porn", "food porn", "ruin porn", "trauma porn", "poverty porn", "disaster porn",
        "war porn", "child pornography",
    ];

    private static readonly Word[] MoonfinWords = [.. Keywords.Select(keyword => new Word(keyword, Boundary.Ascii))];
    private static readonly Word[] PortfolioWords = [.. Additions.Select(keyword => new Word(Folded(keyword), Boundary.SpacedScripts))];
    private static readonly Word[] TmdbKeywordWords = [.. TmdbKeywords.Select(keyword => new Word(Folded(keyword), Boundary.SpacedScripts))];

    /// <summary>How <c>\b</c> reads a word.</summary>
    private enum Boundary
    {
        /// <summary>As Dart's <c>RegExp</c> does without Unicode: ASCII letters, digits and underscores.</summary>
        Ascii,

        /// <summary>Any letters, digits and marks of a script that spaces its words.</summary>
        SpacedScripts,
    }

    /// <summary>What's matched of a title: its name and overview, joined by a space, as Moonfin joins them, then
    /// its original title, if it has one.</summary>
    /// <param name="name">Its name.</param>
    /// <param name="originalTitle">Its original title.</param>
    /// <param name="overview">Its overview.</param>
    /// <returns>The text.</returns>
    internal static string Text(string? name, string? originalTitle, string? overview)
    {
        var text = $"{name} {overview}";
        return string.IsNullOrEmpty(originalTitle) ? text : $"{text} {originalTitle}";
    }

    /// <summary>Whether a title's text (<see cref="Text"/>) has one of the keywords.</summary>
    /// <param name="text">The text.</param>
    /// <returns>Whether it has.</returns>
    internal static bool Matches(string text)
    {
        var lowered = AsciiLowered(text);
        if (MoonfinWords.Any(word => word.IsFound(lowered)))
        {
            return true;
        }

        var folded = Folded(text);
        return PortfolioWords.Any(word => word.IsFound(folded));
    }

    /// <summary>Whether any of the names of TMDb's keywords for a title marks it adult content.</summary>
    /// <param name="keywords">The names of TMDb's keywords for it.</param>
    /// <returns>Whether one does.</returns>
    internal static bool MarksAdultContent(IEnumerable<string> keywords) => keywords.Any(keyword =>
    {
        var name = Folded(keyword);
        return !TmdbKeywordExceptions.Contains(name) && TmdbKeywordWords.Any(word => word.IsFound(name));
    });

    /// <summary>
    /// <paramref name="text"/> whatever its case, accents and width, as the app folds it (Foundation's folding,
    /// case, diacritic and width insensitive): "Érotique" as "erotique", "ＡＶ" as "av", "ß" as "ss". Kana,
    /// Hangul, Chinese, Thai and Devanagari stay as they are.
    /// </summary>
    /// <param name="text">The text.</param>
    /// <returns>It, folded.</returns>
    internal static string Folded(string text)
    {
        var widened = new StringBuilder(text.Length);
        foreach (var rune in text.EnumerateRunes())
        {
            switch (rune.Value)
            {
                case >= 0xFF01 and <= 0xFF5E:
                    // Full-width ASCII.
                    widened.Append((char)(rune.Value - 0xFEE0));
                    break;
                case (>= 0xFF61 and <= 0xFF9D) or (>= 0xFB00 and <= 0xFB06):
                    // Half-width katakana as full-width, and Latin ligatures as their letters, as case folding has them.
                    widened.Append(rune.ToString().Normalize(NormalizationForm.FormKC));
                    break;
                default:
                    widened.Append(rune.ToString());
                    break;
            }
        }

        var decomposed = widened.ToString().Normalize(NormalizationForm.FormD);
        var stripped = new StringBuilder(decomposed.Length);
        foreach (var character in decomposed)
        {
            // The combining accents of Latin, Greek and Cyrillic letters, as Foundation drops them; kana's voicing
            // marks and the vowel signs of Indic scripts stay.
            if (character is < '\u0300' or > '\u036F')
            {
                stripped.Append(character);
            }
        }

        return stripped.ToString().Normalize(NormalizationForm.FormC).ToLowerInvariant().Replace("ß", "ss", StringComparison.Ordinal);
    }

    /// <summary>Whether <paramref name="value"/> is of a script that doesn't space its words: Han, kana, Thai,
    /// Lao, Khmer or Burmese.</summary>
    /// <param name="value">A Unicode scalar.</param>
    /// <returns>Whether it is.</returns>
    internal static bool IsUnspaced(int value) => value is
        (>= 0x0E00 and <= 0x0EFF) or (>= 0x1000 and <= 0x109F) or (>= 0x1780 and <= 0x17FF) or (>= 0x3005 and <= 0x3007)
        or (>= 0x3040 and <= 0x30FF) or (>= 0x31F0 and <= 0x31FF) or (>= 0x3400 and <= 0x4DBF) or (>= 0x4E00 and <= 0x9FFF)
        or (>= 0xF900 and <= 0xFAFF) or (>= 0xFF66 and <= 0xFF9F) or (>= 0x20000 and <= 0x3FFFF);

    /// <summary>ASCII capitals as small letters, as Dart compares letters ignoring case; anything else as it is.</summary>
    private static string AsciiLowered(string text) => string.Create(text.Length, text, static (span, source) =>
    {
        for (var index = 0; index < source.Length; index++)
        {
            var character = source[index];
            span[index] = character is >= 'A' and <= 'Z' ? (char)(character + 32) : character;
        }
    });

    private static bool IsAsciiWordCharacter(char character) =>
        character is (>= 'a' and <= 'z') or (>= 'A' and <= 'Z') or (>= '0' and <= '9') or '_';

    /// <summary>Whether <paramref name="rune"/> is part of a word in a script that spaces its words: a letter,
    /// digit or mark, but not Han, kana, Thai, Lao, Khmer or Burmese.</summary>
    private static bool IsWordRune(Rune rune)
    {
        if (rune.IsAscii)
        {
            return IsAsciiWordCharacter((char)rune.Value);
        }

        if (IsUnspaced(rune.Value))
        {
            return false;
        }

        return Rune.GetUnicodeCategory(rune) switch
        {
            UnicodeCategory.UppercaseLetter or UnicodeCategory.LowercaseLetter or UnicodeCategory.TitlecaseLetter
                or UnicodeCategory.ModifierLetter or UnicodeCategory.OtherLetter or UnicodeCategory.DecimalDigitNumber
                or UnicodeCategory.LetterNumber or UnicodeCategory.OtherNumber or UnicodeCategory.NonSpacingMark
                or UnicodeCategory.SpacingCombiningMark => true,
            _ => false,
        };
    }

    /// <summary>A keyword: its letters, and whether a word must start or end at either end (<c>\b</c>).</summary>
    private sealed class Word
    {
        private const string Mark = @"\b";

        private readonly string _letters;
        private readonly bool _startsWord;
        private readonly bool _endsWord;
        private readonly Boundary _boundary;

        public Word(string keyword, Boundary boundary)
        {
            _startsWord = keyword.StartsWith(Mark, StringComparison.Ordinal);
            _endsWord = keyword.EndsWith(Mark, StringComparison.Ordinal);
            var start = _startsWord ? Mark.Length : 0;
            _letters = keyword[start..(keyword.Length - (_endsWord ? Mark.Length : 0))];
            _boundary = boundary;
        }

        /// <summary>Whether it's in <paramref name="text"/> (lowercased, or folded), where a word starts or ends
        /// if it must.</summary>
        public bool IsFound(string text)
        {
            if (_letters.Length == 0)
            {
                return false;
            }

            var start = 0;
            while (start <= text.Length - _letters.Length)
            {
                var index = text.IndexOf(_letters, start, StringComparison.Ordinal);
                if (index < 0)
                {
                    return false;
                }

                var end = index + _letters.Length;
                if (!(_startsWord && index > 0 && EndsInWord(text, index)) && !(_endsWord && end < text.Length && StartsInWord(text, end)))
                {
                    return true;
                }

                start = index + 1;
            }

            return false;
        }

        /// <summary>Whether the character ending just before <paramref name="before"/> is part of a word.</summary>
        private bool EndsInWord(string text, int before)
        {
            if (_boundary == Boundary.Ascii)
            {
                return IsAsciiWordCharacter(text[before - 1]);
            }

            var start = before - 1;
            if (char.IsLowSurrogate(text[start]) && start > 0 && char.IsHighSurrogate(text[start - 1]))
            {
                start--;
            }

            return Rune.DecodeFromUtf16(text.AsSpan(start, before - start), out var rune, out _) == System.Buffers.OperationStatus.Done && IsWordRune(rune);
        }

        /// <summary>Whether the character starting at <paramref name="at"/> is part of a word.</summary>
        private bool StartsInWord(string text, int at)
        {
            if (_boundary == Boundary.Ascii)
            {
                return IsAsciiWordCharacter(text[at]);
            }

            return Rune.DecodeFromUtf16(text.AsSpan(at), out var rune, out _) == System.Buffers.OperationStatus.Done && IsWordRune(rune);
        }
    }
}
