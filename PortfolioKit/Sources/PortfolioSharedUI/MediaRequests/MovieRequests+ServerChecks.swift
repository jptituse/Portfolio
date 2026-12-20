import PortfolioShared
import PortfolioSharedJellyfinClient

// Whether titles beyond the server are adult content, and when movies came out to watch at home, asked of
// the profile's server where Portfolio's plugin checks them (`TitleCheck`, the plugin's `TitleChecks`), by
// the app's own rules: so a list costs one ask rather than one a title, needs no TMDb key of the app's, and
// the server looks each title up once for everyone on it. Without it, TMDb's keywords and Seerr's releases
// are asked from here, title by title (`checkKeywords(of:)`, `released(_:limit:now:)`). Whether to hide
// adult content stays the profile's, decided here (`hides(_:)`), which still reads each title's words as
// it's listed, in the language Portfolio shows in, beside what the server read in the Seerr's.

extension MovieRequests {
    /// Whether the profile's server checks titles beyond it through Portfolio's plugin: it has the plugin,
    /// and its admin has set up a Seerr (`JellyfinServerClient.portfolioFeatures(session:)`). Asked at most
    /// every `titleChecksLifetime`, shared by whoever asks meanwhile; once it has said, what it last said
    /// stands while it's asked again, and while it can't be reached. Until it has, it's waited for.
    func checksTitlesOnServer() async -> Bool {
        guard let session = sessionManager.state.session else { return false }
        if let offer = titleChecksOffer, ContinuousClock.now - offer.asked < titleChecksLifetime {
            return serverHasSaidOfTitleChecks ? serverChecksTitles : await offer.finding.value
        }
        let finding = Task { [client] in
            if let features = try? await client.portfolioFeatures(session: session) {
                serverChecksTitles = features.contains(JellyfinServerClient.titleChecksFeature)
                serverHasSaidOfTitleChecks = true
            }
            return serverChecksTitles
        }
        titleChecksOffer = (.now, finding)
        return serverHasSaidOfTitleChecks ? serverChecksTitles : await finding.value
    }

    /// Asks the profile's server about each of `titles` beyond it, a movie or a show with a TMDb ID, that
    /// it hasn't said enough of yet (`needsServerCheck(_:)`), all in one ask, shared by whoever asks
    /// meanwhile, and notes what it says: of adult content in `keywordChecks`, as TMDb's keywords would,
    /// and of a movie's release at home in `serverHomeReleases`. What it didn't say, or couldn't, is
    /// unknown, so the title is left out this time and asked again next time. It returns once they're all
    /// known, or at once if the task is cancelled, while the ask goes on.
    func checkOnServer(_ titles: [MediaItem]) async {
        guard let session = sessionManager.state.session else { return }
        var waiting: [Task<Void, any Error>] = []
        var asking: [MediaItem.ID: TitleCheck.Title] = [:]
        for item in titles where !item.isOnServer {
            guard let title = TitleCheck.Title(item) else { continue }
            if let lookup = serverCheckLookups[item.id] {
                waiting.append(lookup)
            } else if needsServerCheck(item) {
                asking[item.id] = title
            }
        }
        if !asking.isEmpty {
            let lookup = Task<Void, any Error> { [client] in
                let checks = try? await client.checkTitles(Array(asking.values), session: session)
                for (id, title) in asking {
                    serverCheckLookups[id] = nil
                    guard let check = checks?[title], let isAdult = check.isAdultContent else {
                        keywordChecks[id] = .unknown
                        continue
                    }
                    keywordChecks[id] = isAdult ? .adult : .clean
                    if title.kind == .movie, let isOut = check.isOutAtHome {
                        // Out by the server's clock, it's out; else out once its release at home comes.
                        serverHomeReleases[id] = .some(isOut ? .distantPast : check.homeReleaseDate)
                    }
                }
            }
            for id in asking.keys {
                serverCheckLookups[id] = lookup
            }
            waiting.append(lookup)
        }
        for lookup in waiting {
            do { try await lookup.valueUnlessCancelled } catch { return }
        }
    }

    /// Whether the server hasn't said enough of `title` yet: whether it's adult content, and for a movie,
    /// when it came out at home.
    private func needsServerCheck(_ title: MediaItem) -> Bool {
        [nil, .unknown].contains(keywordChecks[title.id]) || (title.kind == .movie && serverHomeReleases[title.id] == nil)
    }
}
