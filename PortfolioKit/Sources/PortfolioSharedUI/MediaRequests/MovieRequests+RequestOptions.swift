import Foundation
import PortfolioShared
import PortfolioSharedSeerrClient

// What the profile may choose as they request a movie: asked as a movie's page opens, so Request opens its
// panel at once.

extension MovieRequests {
    /// What the profile may choose as they request a movie (`MovieRequestOffer`): what Seerr lets them do,
    /// and, if that's any of it, its Radarr servers with what each offers. Asked once per sign-in and
    /// kept, shared by whoever asks meanwhile. Nil while Seerr isn't available, or if it couldn't say,
    /// which is asked again next time: Request then asks at once, as for someone with nothing to choose.
    func requestOffer() async -> MovieRequestOffer? {
        await findingRequestOffer()?.value
    }

    /// Asks Seerr what the profile may choose as they request a movie, unless that's known or on its way,
    /// without waiting for the answer: for a movie's page, as it opens.
    func prepareRequestOffer() {
        _ = findingRequestOffer()
    }

    private func findingRequestOffer() -> Task<MovieRequestOffer?, Never>? {
        #if DEBUG
        if usesSampleRequests { return Task { .sample } }
        #endif
        guard isAvailable, let profile, let session = accounts.session(for: profile) else { return nil }
        let signIn = "\(session.user.id)@\(session.server.url.absoluteString)"
        if let known = requestOffer, known.signIn == signIn { return known.finding }
        let finding = Task { [weak self] () -> MovieRequestOffer? in
            guard let self else { return nil }
            let offer = await self.askOffer()
            // One Seerr couldn't say is asked again next time.
            if offer == nil, self.requestOffer?.signIn == signIn { self.requestOffer = nil }
            return offer
        }
        requestOffer = (signIn, finding)
        return finding
    }

    /// What Seerr lets the profile do, then, only if that's choosing anything, its Radarr servers: for
    /// most, who may only ask, that's all.
    private func askOffer() async -> MovieRequestOffer? {
        guard let permissions = try? await signedIn({ [accounts] session in try await accounts.client.permissions(of: session) }) else {
            return nil
        }
        guard permissions.canRequest4KMovies || permissions.canChooseRequestOptions else {
            return MovieRequestOffer(permissions: permissions, servers: [])
        }
        guard let servers = try? await signedIn({ [accounts] session in try await accounts.client.radarrServers(session: session) }) else {
            return nil
        }
        return MovieRequestOffer(permissions: permissions, servers: servers)
    }

    #if DEBUG
    /// Makes believe a Seerr offers an admin's choices (`MovieRequestOffer.sample`) and takes requests,
    /// marking each movie requested, for UI tests: the sample session has no Seerr. It turns down one for
    /// the 4K version, as Seerr does once the profile's movie quota is used up, so UI tests can see a
    /// request fail, and so the sample collection's last movie (`MediaItem.sampleCollectionMovies`), as
    /// if the quota ran out partway through asking for the collection.
    public func useSampleRequests() {
        usesSampleRequests = true
    }

    /// A request for `movie`, made believe: every card of it shows it's asked for, unless it's for the
    /// 4K version.
    ///
    /// - Throws: `SeerrError.notAllowed` with Seerr's words for a quota used up, for the 4K version, or
    ///   the sample collection's last movie.
    func sampleRequest(_ movie: MediaItem, options: MovieRequestOptions?) throws -> MediaRequest {
        // Seerr's own words for it (its `QuotaRestrictedError`).
        if options?.is4K == true || movie.id == MediaItem.sampleCollectionMovies.last?.id {
            throw SeerrError.notAllowed("Movie Quota exceeded.")
        }
        updates.update(.requested, for: movie.id)
        return MediaRequest(id: "sample-\(movie.id)", status: .requested)
    }
    #endif
}
