using System.Globalization;
using System.Text;

namespace Jellyfin.Plugin.Portfolio.Home;

/// <summary>
/// Strings compared as the app's Swift compares them, so what the plugin ports of the app (<see cref="Taste"/>,
/// <see cref="ShowTaste"/>) matches names and breaks ties as the app does.
/// </summary>
/// <remarks>
/// <para>
/// <see cref="Canonical"/> is Swift's <c>String</c> itself: two strings are equal when they're canonically
/// equivalent ("é" as one character or as "e" and an accent), and ordered by their Unicode scalars once both are in
/// NFC, where C#'s ordinal comparison goes by UTF-16 code units, unnormalized. A string with a lone surrogate, which
/// Swift's strings never hold, is read with U+FFFD in its place, as Swift reads one.
/// </para>
/// <para>
/// <see cref="StandardCompare"/> is Foundation's <c>localizedStandardCompare</c>, as it orders names on a Mac in
/// English (checked there against Swift with names differing in case, width, accents, digits and leading zeros).
/// </para>
/// </remarks>
internal sealed class AppStringComparer : IEqualityComparer<string>, IComparer<string>
{
    /// <summary>Swift's own <c>==</c>, <c>&lt;</c> and hashing of strings.</summary>
    internal static readonly AppStringComparer Canonical = new();

    private AppStringComparer()
    {
    }

    /// <summary>Whether two strings are canonically equivalent, as Swift's <c>==</c> says.</summary>
    /// <param name="x">One.</param>
    /// <param name="y">The other.</param>
    /// <returns>Whether they're equal.</returns>
    public bool Equals(string? x, string? y)
    {
        if (ReferenceEquals(x, y))
        {
            return true;
        }

        return x is not null && y is not null && string.Equals(Normalized(x), Normalized(y), StringComparison.Ordinal);
    }

    /// <summary>A hash that's the same for strings that are canonically equivalent.</summary>
    /// <param name="obj">The string.</param>
    /// <returns>Its hash.</returns>
    public int GetHashCode(string obj) => StringComparer.Ordinal.GetHashCode(Normalized(obj));

    /// <summary>How two strings are ordered by Swift's <c>&lt;</c>: by their Unicode scalars in NFC, a string before
    /// any it begins.</summary>
    /// <param name="x">One.</param>
    /// <param name="y">The other.</param>
    /// <returns>Less than 0 if <paramref name="x"/> comes first, 0 if they're equal, more than 0 if it comes
    /// after.</returns>
    public int Compare(string? x, string? y)
    {
        if (ReferenceEquals(x, y))
        {
            return 0;
        }

        if (x is null || y is null)
        {
            return x is null ? -1 : 1;
        }

        var first = Normalized(x).EnumerateRunes();
        var second = Normalized(y).EnumerateRunes();
        while (true)
        {
            var hasFirst = first.MoveNext();
            var hasSecond = second.MoveNext();
            if (!hasFirst || !hasSecond)
            {
                return hasFirst.CompareTo(hasSecond);
            }

            var order = first.Current.Value.CompareTo(second.Current.Value);
            if (order != 0)
            {
                return order;
            }
        }
    }

    /// <summary>How two names are ordered by Foundation's <c>localizedStandardCompare</c>, which orders them as
    /// the Finder does: whatever their case and width, with numbers by their value ("Alien 2" before "Alien 10"),
    /// accents counting; then, between names alike that way, lowercase first; then by their characters as they are,
    /// left to right, a run of digits read as one, by its value, then the one with more leading zeros after ("Moon
    /// 2" before "Moon 02"). Only names that are the very same come out equal.</summary>
    /// <remarks>Foundation orders them in the device's language, and the server doesn't know the viewer's, so this
    /// orders them in the invariant culture, which is ICU's root order, as English is.</remarks>
    /// <param name="first">One name.</param>
    /// <param name="second">The other.</param>
    /// <returns>Less than 0 if <paramref name="first"/> comes first, 0 if they're the same, more than 0 if it comes
    /// after.</returns>
    internal static int StandardCompare(string first, string second)
    {
        var names = CultureInfo.InvariantCulture.CompareInfo;
        var order = names.Compare(first, second, CompareOptions.IgnoreCase | CompareOptions.IgnoreWidth | CompareOptions.NumericOrdering);
        if (order == 0)
        {
            order = names.Compare(first, second, CompareOptions.IgnoreWidth | CompareOptions.NumericOrdering);
        }

        return order != 0 ? Math.Sign(order) : LiteralCompare(first, second);
    }

    /// <summary>The last of <c>localizedStandardCompare</c>'s orders: by UTF-16 code units, left to right, but a run of
    /// ASCII digits on both sides as one, by its value, then the longer run, with more leading zeros, after.</summary>
    /// <param name="first">One name.</param>
    /// <param name="second">The other.</param>
    /// <returns>Less than 0 if <paramref name="first"/> comes first, 0 if they're the same, more than 0 if it comes
    /// after.</returns>
    private static int LiteralCompare(string first, string second)
    {
        int i = 0, j = 0;
        while (i < first.Length && j < second.Length)
        {
            if (char.IsAsciiDigit(first[i]) && char.IsAsciiDigit(second[j]))
            {
                var firstRun = Digits(first, i);
                var secondRun = Digits(second, j);
                var firstValue = firstRun.TrimStart('0');
                var secondValue = secondRun.TrimStart('0');
                var order = firstValue.Length != secondValue.Length
                    ? firstValue.Length.CompareTo(secondValue.Length)
                    : firstValue.SequenceCompareTo(secondValue);
                if (order == 0)
                {
                    order = firstRun.Length.CompareTo(secondRun.Length);
                }

                if (order != 0)
                {
                    return Math.Sign(order);
                }

                i += firstRun.Length;
                j += secondRun.Length;
            }
            else if (first[i] != second[j])
            {
                return Math.Sign(first[i].CompareTo(second[j]));
            }
            else
            {
                i++;
                j++;
            }
        }

        return (first.Length - i).CompareTo(second.Length - j);
    }

    /// <summary>The run of ASCII digits in <paramref name="text"/> from <paramref name="start"/>.</summary>
    /// <param name="text">The text.</param>
    /// <param name="start">Where the run starts.</param>
    /// <returns>The run.</returns>
    private static ReadOnlySpan<char> Digits(string text, int start)
    {
        var end = start;
        while (end < text.Length && char.IsAsciiDigit(text[end]))
        {
            end++;
        }

        return text.AsSpan(start, end - start);
    }

    /// <summary>A string in NFC, as Swift compares it, with U+FFFD in place of a lone surrogate.</summary>
    /// <param name="text">The string.</param>
    /// <returns>It in NFC.</returns>
    private static string Normalized(string text)
    {
        if (Ascii.IsValid(text))
        {
            return text;
        }

        try
        {
            return text.IsNormalized() ? text : text.Normalize();
        }
        catch (ArgumentException)
        {
            // A lone surrogate, which normalizing turns away: Swift's strings hold U+FFFD in its place.
            return string.Concat(text.EnumerateRunes().Select(rune => rune.ToString())).Normalize();
        }
    }
}
