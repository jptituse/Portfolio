using Jellyfin.Plugin.Portfolio.Home;

namespace Jellyfin.Plugin.Portfolio.Tests.Home;

/// <summary>Strings compared as the app's Swift compares them, against what Swift itself answered on a Mac in
/// English (<c>localizedStandardCompare</c>, and <c>String</c>'s own <c>==</c> and <c>&lt;</c>).</summary>
public sealed class AppStringComparerTests
{
    [Fact]
    public void OrdersNamesAsLocalizedStandardCompareDoes()
    {
        string[] names =
        [
            "moon", "Moon", "MOON", "Alien 10", "Alien 2", "Alien", "aliens", "Élan", "elan", "Elan", "Ｍoon", "Moon!",
            "Moon 02", "Moon 2", "Zoë", "Zoe", "zoe", "Æon", "Aeon", "the Thing", "The Thing", "Ⅷ", "8", "Amélie", "Amelie",
            "ß", "ss", "co-op", "coop", "a b", "ab", "Ab",
        ];

        var sorted = names.ToList();
        sorted.Sort(AppStringComparer.StandardCompare);

        Assert.Equal(
            [
                "8", "a b", "ab", "Ab", "Aeon", "Æon", "Alien", "Alien 2", "Alien 10", "aliens", "Amelie", "Amélie", "co-op",
                "coop", "elan", "Elan", "Élan", "moon", "Moon", "Ｍoon", "MOON", "Moon 2", "Moon 02", "Moon!", "ss", "ß",
                "the Thing", "The Thing", "Ⅷ", "zoe", "Zoe", "Zoë",
            ],
            sorted);
    }

    [Theory]
    [InlineData("moon", "Moon", -1)]
    [InlineData("Moon", "MOON", -1)]
    [InlineData("Ｍoon", "Moon", 1)]
    [InlineData("ß", "ss", 1)]
    [InlineData("Élan", "Elan", 1)]
    [InlineData("é", "é", -1)]
    [InlineData("Moon 02", "Moon 2", 1)]
    [InlineData("moon 02", "Moon 2", -1)]
    [InlineData("Moon 02", "moon 2", 1)]
    [InlineData("Moon 2a", "Moon 02b", -1)]
    [InlineData("Moon 02a", "Moon 2b", -1)]
    [InlineData("x002", "x02", 1)]
    [InlineData("a02b1", "a2b01", 1)]
    [InlineData("a2b01", "a02b1", -1)]
    [InlineData("Ａ02", "A2", 1)]
    [InlineData("a 2", "a 02 ", -1)]
    [InlineData("Ａ2", "A02", 1)]
    [InlineData("A02", "Ａ2", -1)]
    [InlineData("é2", "é02", -1)]
    [InlineData("é02", "é2", 1)]
    [InlineData("2Ａ", "02A", -1)]
    [InlineData("x٢", "x2", 1)]
    [InlineData("x02", "x٢", -1)]
    [InlineData("Moon", "Moon", 0)]
    public void BreaksTiesBetweenNamesAsLocalizedStandardCompareDoes(string first, string second, int order)
    {
        Assert.Equal(order, AppStringComparer.StandardCompare(first, second));
    }

    [Fact]
    public void MatchesStringsThatAreCanonicallyEquivalent()
    {
        var comparer = AppStringComparer.Canonical;

        Assert.True(comparer.Equals("Comédie", "Comédie"));
        Assert.Equal(comparer.GetHashCode("Comédie"), comparer.GetHashCode("Comédie"));
        Assert.Equal(0, comparer.Compare("Comédie", "Comédie"));
        Assert.False(comparer.Equals("Comedie", "Comédie"));
        // A lone surrogate reads as U+FFFD, as it does in Swift's strings.
        Assert.True(comparer.Equals("\ud800", "�"));
    }

    [Fact]
    public void OrdersStringsByTheirUnicodeScalars()
    {
        var comparer = AppStringComparer.Canonical;

        // By UTF-16 code units, the emoji's surrogates come before U+FFFD.
        Assert.True(comparer.Compare("�", "😀") < 0);
        Assert.True(comparer.Compare("Drama", "Dramas") < 0);
        Assert.True(comparer.Compare("Z", "a") < 0);
    }
}
