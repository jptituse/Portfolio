using Jellyfin.Plugin.Portfolio.Seerr;

namespace Jellyfin.Plugin.Portfolio.Tests.Seerr;

/// <summary>The plugin's adult content rule, against the app's own cases (<c>AdultContentTests</c>, whose every
/// <c>matches</c> case is here), so the two decide alike.</summary>
public sealed class AdultContentTests
{
    [Theory]
    [InlineData(true, "Sex Education", null, null)]
    [InlineData(true, "The Thomas Crown Affair", null, null)]
    [InlineData(true, "Sex and the City", null, null)]
    [InlineData(false, "Sexy Beast", null, null)]
    [InlineData(false, "Essex Boys", null, null)]
    [InlineData(false, "Love Affairs", null, null)]
    [InlineData(false, "Escorting", null, null)]
    [InlineData(true, "Pornos", null, null)]
    [InlineData(false, "Uporno", null, null)]
    [InlineData(true, "Sex-Ed", null, null)]
    [InlineData(true, "Sex's Story", null, null)]
    [InlineData(true, "sex.com", null, null)]
    [InlineData(true, "(Sex)", null, null)]
    [InlineData(true, "Sexé", null, null)]
    [InlineData(false, "Sex2", null, null)]
    [InlineData(false, "Sex_Ed", null, null)]
    [InlineData(true, "Asexual", null, null)]
    [InlineData(true, "Homoerotica", null, null)]
    [InlineData(true, "Strippers", null, null)]
    [InlineData(true, "Prostitutes and Thieves", null, null)]
    [InlineData(true, "An Adult Film Story", null, null)]
    [InlineData(true, "Adult Films", null, null)]
    [InlineData(false, "Adult  Film", null, null)]
    [InlineData(true, "NUDITY", null, null)]
    [InlineData(true, "xXx", null, null)]
    [InlineData(true, "BDSM", null, null)]
    [InlineData(false, "\u212Ainky", null, null)]
    [InlineData(true, "Pretty Woman", null, "A businessman hires an escort for a week.")]
    [InlineData(true, "Unfaithful", null, "A suburban wife's affair turns dangerous.")]
    [InlineData(false, "Arrival", null, "A linguist works with the military to communicate with aliens.")]
    [InlineData(false, "Arrival", null, null)]
    [InlineData(true, "The Adult", null, "Film Club")]
    [InlineData(true, "Sex", null, null)]
    [InlineData(true, "Hong Kong porno guide: Onna asobi no passport", "香港ポルノガイド　女遊びのパスポート", "Nikkatsu Roman Porno")]
    [InlineData(true, "Joshi Gakusei: Shojo Asobi", "女子学生　処女遊び", "Early pink film directed by Sôjirô Motoki.")]
    [InlineData(true, "Pleasure Campus: Secret Games", "快楽学園　禁じられた遊び", "A high school girl has a very very bad day. She is disciplined for disrupting class and sent to clean lab equipment. Feeling horny she uses a phallic looking test tube to pleasure herself.")]
    [InlineData(true, "Seifuku yurizoku: Warui asobi", "制服百合族 悪い遊び", "The film depicts two girls who are wavering in their longing for the same sex.")]
    [InlineData(false, "Joshidaisei: Môteru Utamaro asobi", "女子大生　モーテル歌麿遊び", null)]
    [InlineData(false, "Asobi Asobase - workshop of fun -", "あそびあそばせ", "During recess, Olivia, a foreign transfer student who doesn't know English, plays a game of \"look-the-other-way\" with Hanako Honda, a loud-mouthed airhead.")]
    [InlineData(false, "The Forbidden Play", "禁じられた遊び", "A boy, after tragically losing his mother in an accident, performs a resurrection spell in the hope of reviving her. However, he ends up awakening something evil.")]
    [InlineData(false, "Playtime Never Ends", "遊びの時間は終らない", "A serious-minded policeman plays the role of robber in a police training operation against bank robberies.")]
    [InlineData(false, "Girl Boss: Crazy Ball Game", "女番長 玉突き遊び", "Released from reform school, the Girl Boss and her girl gang enter into conflict with another girl gang who are allied to the powerful Yakuza Boss.")]
    [InlineData(false, "Uzaki-chan Wants to Hang Out!", "宇崎ちゃんは遊びたい！", "Shinichi Sakurai’s one wish is for a little peace and quiet. But Hana Uzaki — his boisterous, well-endowed underclassman — has other plans.")]
    [InlineData(false, "Dangerous Games", "女子学園　悪い遊び", "Drama is afoot at Shirobara Middle School when the bold Henmi Ryoko transfers into Class A, 9th Grade.")]
    [InlineData(true, "人妻の秘密", null, null)]
    [InlineData(true, "Danchizuma: Hirusagari no jōji", "団地妻 昼下りの情事", null)]
    [InlineData(true, "Chikan Densha", null, null)]
    [InlineData(true, "A former AV actress returns home.", null, null)]
    [InlineData(true, "Gravure Idol Diary", null, null)]
    [InlineData(true, "Pornographic Films", null, null)]
    [InlineData(false, "The Idiot", "白痴", null)]
    [InlineData(false, "Oppai Volleyball", "おっぱいバレー", null)]
    [InlineData(false, "From Eroica with Love", "エロイカより愛をこめて", null)]
    [InlineData(false, "The Naked General", "裸の大将", null)]
    [InlineData(false, "Spirited Away", "千と千尋の神隠し", null)]
    [InlineData(false, "Java Heat", null, null)]
    [InlineData(false, "A Slav Actress", null, null)]
    [InlineData(true, "Una película erótica española", null, null)]
    [InlineData(true, "Un film érotique", null, null)]
    [InlineData(true, "Ein Erotikfilm aus den Siebzigern", null, null)]
    [InlineData(true, "Clássico do cinema PORNÔ", null, null)]
    [InlineData(true, "Uma comédia sobre sexo e luxúria", null, null)]
    [InlineData(true, "Una commedia sexy all'italiana", null, null)]
    [InlineData(true, "Эротическая драма", null, null)]
    [InlineData(true, "Порнофильм", null, null)]
    [InlineData(true, "에로영화", null, null)]
    [InlineData(true, "한국 에로 영화", null, null)]
    [InlineData(true, "三級片", null, null)]
    [InlineData(true, "香港色情片", null, null)]
    [InlineData(true, "หนังอีโรติก", null, null)]
    [InlineData(true, "Phim khiêu dâm", null, null)]
    [InlineData(true, "Film bokep", null, null)]
    [InlineData(true, "סרט פורנו", null, null)]
    [InlineData(true, "人気ＡＶ女優の告白", null, null)]
    [InlineData(false, "Упорный", null, null)]
    [InlineData(false, "Секстет", null, null)]
    [InlineData(false, "سکسکه", null, null)]
    [InlineData(true, "Секс в большом городе", null, null)]
    [InlineData(true, "人気AV女優", null, null)]
    [InlineData(false, "Brava女優", null, null)]
    [InlineData(false, "Sexta-feira", null, null)]
    [InlineData(false, "Erosion", null, null)]
    [InlineData(false, "Nackt unter Wölfen", null, null)]
    [InlineData(false, "La maja desnuda", null, null)]
    [InlineData(false, "Una serie de animación para adultos.", null, null)]
    [InlineData(false, "Мультфильм для взрослых", null, null)]
    [InlineData(false, "Ερωτική κομεντί", null, null)]
    [InlineData(false, "에로이카", null, null)]
    [InlineData(false, "成人礼", null, null)]
    public void DecidesAsTheAppDoes(bool isAdult, string name, string? originalTitle, string? overview)
    {
        Assert.Equal(isAdult, AdultContent.Matches(AdultContent.Text(name, originalTitle, overview)));
    }

    [Fact]
    public void JoinsTheNameAndOverviewWithASpaceThenTheOriginalTitle()
    {
        Assert.Equal("Arrival Aliens land.", AdultContent.Text("Arrival", null, "Aliens land."));
        Assert.Equal("Arrival ", AdultContent.Text("Arrival", null, null));
        Assert.Equal("Spirited Away A girl. 千と千尋の神隠し", AdultContent.Text("Spirited Away", "千と千尋の神隠し", "A girl."));
    }

    [Theory]
    [InlineData("Érotique", "erotique")]
    [InlineData("ＡＶ女優", "av女優")]
    [InlineData("ポルノ", "ポルノ")]
    [InlineData("PORNÔ", "porno")]
    [InlineData("ß", "ss")]
    [InlineData("ﬁlm", "film")]
    [InlineData("İstanbul", "istanbul")]
    [InlineData("포르노", "포르노")]
    [InlineData("सेक्स", "सेक्स")]
    [InlineData("ά", "α")]
    [InlineData("ё", "е")]
    [InlineData("ｶ", "カ")]
    public void FoldsAsFoundationDoes(string text, string folded)
    {
        // As Swift's folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        // gave them on a Mac.
        Assert.Equal(folded, AdultContent.Folded(text));
    }

    [Theory]
    [InlineData("erotic movie")]
    [InlineData("erotic thriller")]
    [InlineData("Erotica")]
    [InlineData("softcore")]
    [InlineData("pinku eiga")]
    [InlineData("roman porno")]
    [InlineData("pornography")]
    [InlineData("porn star")]
    [InlineData("hentai")]
    [InlineData("ecchi")]
    [InlineData("sexploitation")]
    [InlineData("adult film")]
    [InlineData("gravure idol")]
    [InlineData("bdsm")]
    public void MarksWhatTmdbTagsAsEroticaOrPorn(string keyword)
    {
        Assert.True(AdultContent.MarksAdultContent(["time travel", keyword]));
    }

    [Theory]
    [InlineData("female nudity")]
    [InlineData("sex")]
    [InlineData("extramarital affair")]
    [InlineData("prostitution")]
    [InlineData("sex comedy")]
    [InlineData("foot fetish")]
    [InlineData("homoeroticism")]
    [InlineData("seduction")]
    [InlineData("torture porn")]
    [InlineData("revenge porn")]
    [InlineData("child pornography")]
    public void LeavesAloneWhatTmdbTagsMainstreamFilmsWith(string keyword)
    {
        Assert.False(AdultContent.MarksAdultContent([keyword]));
    }

    [Fact]
    public void MarksNothingWithoutKeywords()
    {
        Assert.False(AdultContent.MarksAdultContent([]));
    }
}
