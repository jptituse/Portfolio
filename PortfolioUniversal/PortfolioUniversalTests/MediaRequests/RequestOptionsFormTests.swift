import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// Request's choices, as a form lays them out, against a Seerr made believe, which offers an admin's
/// choices on two standard servers and a 4K one.
@MainActor
struct RequestOptionsFormTests {
    let profile: CurrentProfileViewModel = {
        let profile = CurrentProfileViewModel.preview()
        profile.movieRequests.useSampleRequests()
        return profile
    }()

    /// Request's choices for a sample movie beyond the server.
    func options() async throws -> MovieRequestOptionsViewModel {
        let suggestion = try #require(RelatedMediaGroup.sampleWithSuggestions.items.first { !$0.isOnServer })
        let request = profile.makeMovieRequest(for: MediaCardViewModel(item: suggestion))
        request.request()
        for _ in 0..<200 where request.requestOptions == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(request.requestOptions)
    }

    @Test func laysTheVersionSideBySide() async throws {
        let form = RequestOptionsForm(try await options().menu)

        let version = try #require(form.sections.first)
        #expect(version.header == "Version")
        guard case .segmented(_, let choices) = try #require(version.rows.first) else {
            Issue.record("The version isn't side by side")
            return
        }
        #expect(choices.map(\.title) == ["Standard", "4K"])
        #expect(RequestOptionsForm.chosen(among: choices)?.title == "Standard")
    }

    @Test func makesEachOfAdvancedsSubmenusAPopUpMenu() async throws {
        let form = RequestOptionsForm(try await options().menu)

        let advanced = try #require(form.sections.last)
        #expect(advanced.header == "Advanced")
        let pickers: [(String, [PlayerMenu.Item])] = advanced.rows.compactMap { row in
            if case .picker(let item, let choices) = row { (item.title, choices) } else { nil }
        }
        #expect(pickers.map(\.0) == ["Server", "Quality Profile", "Root Folder"])
        let folders = try #require(pickers.last?.1)
        #expect(RequestOptionsForm.chosen(among: folders)?.title.hasPrefix("/movies") == true)
        #expect(RequestOptionsForm.label(of: folders[0]).contains(" · "))
    }

    @Test func choosingInAPopUpMenuChoosesInPlace() async throws {
        let options = try await options()
        let form = RequestOptionsForm(options.menu)
        guard case .picker(_, let servers) = try #require(form.sections.last?.rows.first) else {
            Issue.record("Server isn't a pop-up menu")
            return
        }

        options.choose(try #require(servers.first { $0.title.hasPrefix("Radarr Archive") }))

        #expect(options.depth == 1)
        #expect(options.serverID == 1)
    }
}
