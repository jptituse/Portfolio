import PortfolioShared
import PortfolioSharedSeerrClient

// Hiding adult content among Seerr's titles (#80), as Moonfin's NSFW Filter does: while the profile hides
// it (`ProfilePreferences.hidesAdultContent`, on unless they turn it off), every title beyond the server
// whose name, overview or original title has one of Moonfin's keywords, or Portfolio's own in any language
// (`AdultContent`), or that TMDb tags with a keyword for it, is left out, wherever Seerr's titles show:
// Home's suggestions and Top 10s, Discover, a Seerr title's Related, Search, and a collection's movies.
// What's on the server is never left out: Jellyfin's own parental controls cover it. Nor is a title rated
// well by many (`WeightedRating.isTrusted(_:)`, #81, the owner's ask: "present real actual titles that
// unfortunately collide with one of the tags"), whatever its words or TMDb's keywords say; what TMDb or
// Seerr marks adult is left out all the same, before any of this. Requests, which is for managing
// everyone's requests, isn't filtered.

extension MovieRequests {
    /// Whether the profile hides adult content among Seerr's titles: on unless they've turned it off.
    var hidesAdultContent: Bool {
        preferences?.hidesAdultContent ?? true
    }

    /// Of `titles`, those to show the profile, in their order: all of them, unless they hide adult
    /// content, when each one beyond the server that's adult content is left out (`hides(_:)`). Every list
    /// of Seerr's titles goes through it, as it's found, or as it's drawn where it's kept, as Search's are,
    /// so a list that reads on for more as titles are left out (Discover's, the Top 10s) counts these too.
    func withoutAdultContent(_ titles: [MediaItem]) -> [MediaItem] {
        guard hidesAdultContent else { return titles }
        return titles.filter { !hides($0) }
    }

    /// Whether `title` is left out now (`withoutAdultContent(_:)`): the profile hides adult content, and
    /// it's beyond the server and not rated well by many (`WeightedRating.isTrusted(_:)`), with one of the
    /// keywords in its name, overview or original title (`AdultContent`), or TMDb's keywords for it, as
    /// last asked, mark it so (`isAdultByKeywords(_:)`), or it's a collection every movie of which beyond
    /// the server is, so that, left out, there's nothing of it to ask for.
    func hides(_ title: MediaItem) -> Bool {
        guard hidesAdultContent, !title.isOnServer, !WeightedRating.isTrusted(title) else { return false }
        return isAdultContent(title) || isAdultByKeywords(title) || (title.kind == .boxSet && adultCollections.contains(title.id))
    }

    /// Whether `title` is left out whatever asking TMDb about its keywords again would say: as
    /// `hides(_:)`, but not for keywords that couldn't be found out, which `checkKeywords(of:)` asks
    /// about again. For leaving out what's known before asking about the rest.
    func hidesWithoutAsking(_ title: MediaItem) -> Bool {
        guard hidesAdultContent, !title.isOnServer, !WeightedRating.isTrusted(title) else { return false }
        return isAdultContent(title) || keywordChecks[title.id] == .adult
            || (title.kind == .boxSet && adultCollections.contains(title.id))
    }

    /// Of `titles`, those to show the profile, as `withoutAdultContent(_:)` has them, once TMDb's keywords
    /// for each not known to be adult content have been asked for (`checkKeywords(of:)`), for lists
    /// that don't ask whether a movie is out, which asks about them along with that
    /// (`released(_:limit:now:)`).
    func withoutAdultContentAsking(about titles: [MediaItem]) async -> [MediaItem] {
        let candidates = titles.filter { !hidesWithoutAsking($0) }
        await checkKeywords(of: candidates)
        return withoutAdultContent(candidates)
    }

    /// Whether `title`'s name, overview or original title has one of the keywords (`AdultContent`),
    /// whatever the setting: as read before, else read now, and kept.
    func isAdultContent(_ title: MediaItem) -> Bool {
        let text = AdultContent.text(name: title.name, originalTitle: title.originalTitle, overview: title.overview)
        if let known = adultContent[text] { return known }
        let found = AdultContent.matches(text)
        adultContent[text] = found
        return found
    }

    /// Notes whether a collection beyond the server is adult content, as Seerr describes its movies:
    /// some of them beyond the server, and every one of those adult content (`isAdultContent(_:)`, or by
    /// TMDb's keywords) and not rated well by many (`WeightedRating.isTrusted(_:)`), so that, left out,
    /// the profile has all that's left of it, or there's nothing left. Such a collection is left out along
    /// with them (`hides(_:)`), whatever the setting was as it was described.
    func noteAdultContent(ofCollection collection: MediaItem.ID, movies: [MediaItem]) {
        let beyondServer = movies.filter { !$0.isOnServer }
        let isAdult = { [self] (movie: MediaItem) in !WeightedRating.isTrusted(movie) && (isAdultContent(movie) || isAdultByKeywords(movie)) }
        if !beyondServer.isEmpty, beyondServer.allSatisfy(isAdult) {
            adultCollections.insert(collection)
        } else {
            adultCollections.remove(collection)
        }
    }
}

// MARK: TMDb's keywords

/// What TMDb's keywords for a title beyond the server say of it (`AdultContent.marksAdultContent(_:)`).
enum KeywordCheck: Sendable {
    /// One of them marks it adult content.
    case adult
    /// None of them does.
    case clean
    /// They couldn't be found out: it's left out this time, as Seerr's details that can't be found out
    /// leave a movie out, and they're asked again next time. Also what the profile's server didn't say
    /// (`checkOnServer(_:)`).
    case unknown
}

extension MovieRequests {
    /// How many titles' keywords are asked of TMDb at once: TMDb asks apps to keep under about 50 requests
    /// a second, and each is a small answer, a tenth of a second or so away.
    static let keywordLookupWidth = 8

    /// Asks TMDb for its keywords for each of `titles` beyond the server, a movie or a show, unless what
    /// they say is known (`keywordChecks`) or it's rated well by many, so they'd decide nothing
    /// (`WeightedRating.isTrusted(_:)`), and notes it for `hides(_:)`: only while the profile hides
    /// adult content, and with the key to ask with (`SeerrAccounts.tmdbCredential`). Every title is asked
    /// at once, `keywordLookupWidth` going to TMDb at a time, each once for the profile's session and
    /// shared by whoever asks meanwhile; one that couldn't be found out is asked again. It returns once
    /// they're all known, or at once if the task is cancelled, while the lookups go on. A key TMDb turns
    /// down isn't used again, and its keywords decide nothing.
    ///
    /// Where the profile's server checks titles (`checksTitlesOnServer()`), it's asked instead, about them
    /// all in one ask, with or without a key (`checkOnServer(_:)`).
    func checkKeywords(of titles: [MediaItem]) async {
        guard hidesAdultContent else { return }
        if await checksTitlesOnServer() {
            await checkOnServer(titles.filter { !WeightedRating.isTrusted($0) })
            return
        }
        guard let key = accounts.tmdbCredential else { return }
        var lookups: [Task<KeywordCheck?, any Error>] = []
        for title in titles where !title.isOnServer && !WeightedRating.isTrusted(title) {
            guard let tmdbTitle = TMDbTitle(title), [nil, .unknown].contains(keywordChecks[title.id]) else { continue }
            if let asking = keywordLookups[title.id] {
                lookups.append(asking)
                continue
            }
            let asking = Task<KeywordCheck?, any Error> { [accounts, keywordScheduler] in
                await keywordScheduler.acquire(title.id, priority: .normal)
                let check: KeywordCheck?
                do {
                    check = AdultContent.marksAdultContent(try await accounts.tmdb.keywords(of: tmdbTitle, key: key)) ? .adult : .clean
                } catch TMDbError.invalidKey {
                    accounts.tmdbKeyWasTurnedDown(key)
                    check = nil
                } catch {
                    check = .unknown
                }
                await keywordScheduler.release()
                keywordLookups[title.id] = nil
                if let check { keywordChecks[title.id] = check }
                return check
            }
            keywordLookups[title.id] = asking
            lookups.append(asking)
        }
        for lookup in lookups {
            do { _ = try await lookup.valueUnlessCancelled } catch { return }
        }
    }

    /// Whether TMDb's keywords for `title`, as last asked (`checkKeywords(of:)`), or the profile's server
    /// (`checkOnServer(_:)`), mark it adult content, or, while there's a key or a server to ask, couldn't
    /// be found out or are still being asked for, whatever the setting: a list cut short while they're
    /// asked for, as Home cuts Seerr short, leaves out what it doesn't know yet.
    func isAdultByKeywords(_ title: MediaItem) -> Bool {
        let canAsk = accounts.tmdbCredential != nil || serverChecksTitles
        switch keywordChecks[title.id] {
        case .adult: return true
        case .unknown: return canAsk
        case .clean: return false
        case nil: return (keywordLookups[title.id] != nil || serverCheckLookups[title.id] != nil) && canAsk
        }
    }
}
