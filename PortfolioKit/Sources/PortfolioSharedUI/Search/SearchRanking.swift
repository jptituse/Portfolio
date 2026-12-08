import Foundation
import PortfolioShared

/// How Search orders the titles beyond the server that the request service finds for what's typed, and
/// which of them it shows (#81; the owner's asks: rank them "based on fuzzy matching … and then by critic
/// score", with "a minimum rating", weighted by how many gave it, and "make the cutoff apply for all views
/// of the search").
///
/// Seerr lists them as TMDb's search does, which weighs how well each matches against how popular it is.
/// Here they go by how well each title matches (`Match`), then the best rated first, by TMDb's community
/// rating weighed by how many people gave it (`WeightedRating`), so an odd release, such as a two-minute
/// short few have rated, sinks below the films it shares words with, and one rated 9 by a handful below
/// one rated 8 by thousands. Seerr's search gives no critics' score, which Seerr finds on Rotten Tomatoes
/// one title at a time.
enum SearchRanking {
    /// The least weighted rating (`WeightedRating`) a movie or show beyond the server needs to show in
    /// Search: in Top Results, a genre's filter and Not in Library alike (the owner's call), unless it's
    /// what's typed or isn't out long (`makesTheCut(_:for:now:)`). A title nobody has rated counting as
    /// `WeightedRating.priorRating`, it takes votes to lift one over it: with `minimumVotes`, 20 people
    /// giving it 7.5, 50 giving it 6, 100 giving it 5.5; one rated by thousands needs an average of about
    /// 5. Which, mine, and the owner's to change.
    static let minimumRating = 5.0

    /// How many people must have rated a movie or show beyond the server for it to show in Search at all,
    /// whatever else is so of it, what's typed and what isn't out yet included (the owner's call: "add a
    /// hard vote minimum … I think we should definitively hide them", of titles nobody had rated, at 20,
    /// cutting off "exact title matches below the threshold" and hiding what isn't out yet too). So a
    /// title that isn't out, which TMDb seldom has votes for, seldom shows. Not a collection, which TMDb
    /// doesn't rate.
    static let minimumVotes = 20

    /// How well a title matches what's typed, the best first. Its title and its original title are both
    /// read, folded as `AdultContent` folds text (whatever the case, accents and width), as words: letters
    /// and digits, apostrophes left out, so "Ocean's" is "oceans". Each character of a script that doesn't
    /// space its words (Han, kana, Thai and the like) is a word of its own, so a Japanese title matches by
    /// its characters in order. The last word typed can be partly typed, as Search searches while typing.
    enum Match: Int, Comparable, Sendable {
        /// The title is what's typed, its words run together or not ("spiderman" for "Spider-Man").
        case exact
        /// The title starts with what's typed.
        case prefix
        /// What's typed is in the title, its words in that order.
        case phrase
        /// Every word typed is in the title, in any order.
        case words
        /// Every word typed is in the title or close to a word of it, as a typo is: a letter off in a word
        /// of 4 to 7 letters, two in a longer one.
        case close
        /// None of these: TMDb found it some other way, such as by a title it's known by elsewhere.
        case other

        static func < (lhs: Match, rhs: Match) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// `titles` for `term`, the best match first (`Match`), and among equal matches the best rated first, by
    /// their weighted ratings (`WeightedRating`), those nobody has rated last; otherwise in the order they
    /// came.
    static func ranked(_ titles: [MediaItem], for term: String) -> [MediaItem] {
        let typed = words(term)
        return titles.enumerated()
            .map { (order: $0.offset, title: $0.element, match: match(of: $0.element, to: typed), rating: WeightedRating.of($0.element)) }
            .sorted { first, second in
                if first.match != second.match { return first.match < second.match }
                if first.rating != second.rating { return first.rating > second.rating }
                return first.order < second.order
            }
            .map(\.title)
    }

    /// How well `title`, by its title or its original title, matches `term`.
    static func match(of title: MediaItem, to term: String) -> Match {
        match(of: title, to: words(term))
    }

    /// Whether `title`, found for `term`, shows in Search `now`. A collection always does, as TMDb rates
    /// movies and shows, not collections. Any other needs `minimumVotes`, without exception (the owner's
    /// call). Then what's typed shows, by its title or original title (`Match.exact`), whatever it's
    /// rated: someone who types a title's name is after it. So does one not out yet, or out within
    /// `MovieRequests.homeReleaseWait`, which few have had the chance to rate well. Any other needs a
    /// weighted rating of at least `minimumRating`, one with no date too: it's seldom more than an odd
    /// release.
    static func makesTheCut(_ title: MediaItem, for term: String, now: Date) -> Bool {
        if title.kind == .boxSet { return true }
        guard (title.communityRatingCount ?? 0) >= minimumVotes else { return false }
        if match(of: title, to: term) == .exact { return true }
        if title.premiereDate != nil, MovieRequests.releaseCheck(premiering: title.premiereDate, now: now) != .out { return true }
        return WeightedRating.of(title) >= minimumRating
    }

    // MARK: Matching

    private static func match(of title: MediaItem, to typed: [String]) -> Match {
        guard !typed.isEmpty else { return .other }
        return [title.name, title.originalTitle].compactMap { $0 }.map { match(words($0), to: typed) }.min() ?? .other
    }

    private static func match(_ title: [String], to typed: [String]) -> Match {
        let joinedTitle = title.joined()
        let joinedTyped = typed.joined()
        if title == typed || joinedTitle == joinedTyped { return .exact }
        if starts(title, with: typed, at: 0) || joinedTitle.hasPrefix(joinedTyped) { return .prefix }
        if title.indices.contains(where: { starts(title, with: typed, at: $0) }) { return .phrase }
        let last = typed.count - 1
        if typed.indices.allSatisfy({ index in title.contains { matches(typed[index], $0, isLast: index == last) } }) { return .words }
        if typed.indices.allSatisfy({ index in title.contains { isClose(typed[index], to: $0, isLast: index == last) } }) { return .close }
        return .other
    }

    /// Whether `title`'s words from `start` on are `typed`, the last perhaps partly typed.
    private static func starts(_ title: [String], with typed: [String], at start: Int) -> Bool {
        guard start + typed.count <= title.count else { return false }
        return typed.indices.allSatisfy { matches(typed[$0], title[start + $0], isLast: $0 == typed.count - 1) }
    }

    /// Whether `typed` is `word`, or the start of it if it's the last word typed.
    private static func matches(_ typed: String, _ word: String, isLast: Bool) -> Bool {
        typed == word || (isLast && word.hasPrefix(typed))
    }

    /// Whether `typed` is `word`, or a letter or two off it (`Match.close`), or the start of it so, if it's
    /// the last word typed.
    private static func isClose(_ typed: String, to word: String, isLast: Bool) -> Bool {
        if matches(typed, word, isLast: isLast) { return true }
        let typed = Array(typed)
        let allowed = typed.count >= 8 ? 2 : typed.count >= 4 ? 1 : 0
        guard allowed > 0 else { return false }
        let word = Array(word)
        if distance(typed, word) <= allowed { return true }
        return isLast && word.count > typed.count && distance(typed, Array(word.prefix(typed.count))) <= allowed
    }

    /// How many characters must be added, taken away or changed to make `first` `second` (Levenshtein's
    /// distance).
    private static func distance(_ first: [Character], _ second: [Character]) -> Int {
        guard !first.isEmpty else { return second.count }
        guard !second.isEmpty else { return first.count }
        var previous = Array(0...second.count)
        for (row, character) in first.enumerated() {
            var current = [row + 1] + Array(repeating: 0, count: second.count)
            for column in second.indices {
                let substitution = previous[column] + (character == second[column] ? 0 : 1)
                current[column + 1] = min(substitution, previous[column + 1] + 1, current[column] + 1)
            }
            previous = current
        }
        return previous[second.count]
    }

    /// `text`'s words, folded (`Match`).
    static func words(_ text: String) -> [String] {
        var words: [String] = []
        var word = ""
        func endWord() {
            if !word.isEmpty { words.append(word) }
            word = ""
        }
        for character in AdultContent.folded(text) {
            if character.isLetter || character.isNumber {
                if let scalar = character.unicodeScalars.first, AdultContent.isUnspaced(scalar) {
                    endWord()
                    words.append(String(character))
                } else {
                    word.append(character)
                }
            } else if !apostrophes.contains(character) {
                endWord()
            }
        }
        endWord()
        return words
    }

    private static let apostrophes: Set<Character> = ["'", "\u{2019}", "\u{02BC}"]
}
