import PortfolioShared
import PortfolioSharedJellyfinClient

extension MovieRequests {
    /// The TMDb IDs of the movies (`.movie`), or of the shows (`.series`), the profile can see on its
    /// other servers (#29), so Seerr's suggestions, Discover and a collection's movies to request leave
    /// them out as they leave out the lead server's: the profile has them already. Asked of each server
    /// together, at most every `serverMoviesLifetime`, as the lead's are; a server that can't say adds
    /// none, and is asked again next time. None for a profile of one server.
    func otherServersTMDbIDs(of kind: MediaItem.Kind) async -> Set<Int> {
        let others = Array(sessionManager.state.profile?.sessions.dropFirst() ?? [])
        guard !others.isEmpty else { return [] }
        let now = ContinuousClock.now
        if let kept = otherServersTitles[kind], now - kept.asked < serverMoviesLifetime {
            return await kept.finding.value
        }
        let finding = Task { [client] in
            await withTaskGroup(of: Set<Int>.self) { group in
                for session in others {
                    group.addTask {
                        let found = kind == .series ? try? await client.showTMDbIDs(for: session) : try? await client.movieTMDbIDs(for: session)
                        return Set(found.map { Array($0.values) } ?? [])
                    }
                }
                var found: Set<Int> = []
                for await ids in group { found.formUnion(ids) }
                return found
            }
        }
        otherServersTitles[kind] = (now, finding)
        return await finding.value
    }
}
