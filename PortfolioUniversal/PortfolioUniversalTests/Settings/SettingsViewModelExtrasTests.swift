import Foundation
import PortfolioShared
@testable import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// How iPhone, iPad and Mac lay out the shared Settings menus.
@MainActor
struct SettingsViewModelExtrasTests {
    let settings = SettingsViewModel.preview()

    func section(_ id: String, of menu: SettingsMenu.ID) throws -> SettingsMenu.Section {
        try #require(settings.menu(menu).sections.first { $0.id == id })
    }

    func menu(_ id: SettingsMenu.ID) -> SettingsMenu {
        settings.menu(id)
    }

    func row(_ id: String, in section: SettingsMenu.Section) throws -> SettingsMenu.Row {
        try #require(section.rows.first { $0.id == id })
    }

    // MARK: Pages

    @Test func theFirstMenuListsEachMenuWithItsSymbolOnItsColor() {
        let root = settings.menu(.root)

        #expect(root.rows.map { settings.icon(of: $0, in: root) } == [
            .symbol("info.circle"), .symbol("paintbrush"), .symbol("hifispeaker.2"), .symbol("hammer"), .symbol("play.rectangle"),
            .symbol("person.2"), .symbol("tv"),
        ])
        #expect(settings.header(of: root) == nil)
    }

    @Test func aTopLevelMenusPageIsHeadedByItsIconTitleAndWhatItsFor() {
        #expect(settings.header(of: settings.menu(.video)) == SettingsViewModel.PageHeader(
            icon: .symbol("tv"),
            title: "Video",
            summary: "How Portfolio plays Dolby Vision and lower resolutions."
        ))
    }

    @Test func aboutIsHeadedByPortfoliosOwnIcon() {
        let header = settings.header(of: settings.menu(.about))

        #expect(header?.icon == .portfolio)
        #expect(header?.title == "Portfolio")
    }

    @Test func aMenuOfChoicesIsHeadedByWhatItsForAlone() {
        let header = settings.header(of: settings.menu(.losslessAudio))

        #expect(header?.icon == nil)
        #expect(header?.title == nil)
        #expect(header?.summary?.hasPrefix("Sound the") == true)
    }

    @Test func rowsWithoutAPictureOfTheirOwnHaveNoIcon() throws {
        let audio = settings.menu(.audio)

        #expect(audio.rows.allSatisfy { settings.icon(of: $0, in: audio) == nil })
    }

    // MARK: Descriptions

    @Test func aRowSharingItsSectionHasItsDescriptionUnderIt() throws {
        let audio = try section("audio", of: .audio)
        let dialogue = try row("dialogue", in: audio)

        #expect(settings.subtitle(of: dialogue, in: audio, of: menu(.audio)) == dialogue.description)
        #expect(settings.footer(of: audio, in: menu(.audio)) == nil)
    }

    @Test func aLoneRowsDescriptionIsItsSectionsFooter() throws {
        let developer = try section("developer", of: .developer)
        let ranking = try row("searchRanking", in: developer)

        #expect(settings.footer(of: developer, in: menu(.developer)) == ranking.description)
        #expect(settings.subtitle(of: ranking, in: developer, of: menu(.developer)) == nil)
    }

    @Test func aLoneButtonsDescriptionLeadsItsRowOnAMacAndIsItsFooterElsewhere() {
        let disconnect = SettingsMenu.Row(id: "disconnect", title: "Disconnect Seerr", description: "Signs everyone out of Seerr.",
                                          kind: .destructive) {}
        let section = SettingsMenu.Section(id: "disconnect", rows: [disconnect])
        let seerr = SettingsMenu(id: .seerr(ProfileID(serverID: "server", userID: "alex")), title: "Seerr", tile: .symbol("film.stack"), sections: [section])

        #if os(macOS)
        #expect(settings.subtitle(of: disconnect, in: section, of: seerr) == "Signs everyone out of Seerr.")
        #expect(settings.footer(of: section, in: seerr) == nil)
        #else
        #expect(settings.subtitle(of: disconnect, in: section, of: seerr) == nil)
        #expect(settings.footer(of: section, in: seerr) == "Signs everyone out of Seerr.")
        #endif
    }

    @Test func aRowThatOpensAMenuLeavesItsDescriptionToThatMenusPage() throws {
        let video = try section("video", of: .video)

        #expect(settings.subtitle(of: try row("Dolby Vision FEL", in: video), in: video, of: menu(.video)) == nil)
        #expect(settings.subtitle(of: try row("upscale", in: video), in: video, of: menu(.video))?.hasPrefix("Sharpens video") == true)
    }

    @Test func aChoiceSaysWhatItDoesUnderIt() throws {
        let choices = try section("choices", of: .dolbyVisionFEL)
        let off = try row("Off", in: choices)

        #expect(settings.subtitle(of: off, in: choices, of: menu(.dolbyVisionFEL)) == off.description)
        #expect(off.description != nil)
    }

    // MARK: A Mac's sidebar

    @Test func aMacShowsTheFirstMenuUntilAnotherIsChosen() {
        // The first by name.
        settings.showFirstTopLevelMenu()
        #expect(settings.path == [.about])

        settings.shownTopLevelMenu = .audio
        settings.showFirstTopLevelMenu()

        #expect(settings.path == [.audio])
    }

    @Test func choosingAMenuInTheSidebarStartsThePathOverFromIt() {
        settings.shownTopLevelMenu = .video
        settings.menusOverTopLevel = [.dolbyVisionFEL]
        #expect(settings.path == [.video, .dolbyVisionFEL])
        #expect(settings.menusOverTopLevel == [.dolbyVisionFEL])

        settings.shownTopLevelMenu = .audio

        #expect(settings.path == [.audio])
        #expect(settings.menusOverTopLevel.isEmpty)
    }

    @Test func goingBackInAMacsMenuKeepsTheSidebarsChoice() {
        settings.shownTopLevelMenu = .playback
        settings.menusOverTopLevel = [.skipForward]

        settings.back()

        #expect(settings.shownTopLevelMenu == .playback)
        #expect(settings.menusOverTopLevel.isEmpty)
    }

    // MARK: Closing

    @Test func closingStartsOverOnTheFirstMenuWithNothingLeftAsking() throws {
        settings.path = [.accounts]
        let removeAll = try #require(settings.menu(.accounts).row("removeAll")?.select)
        let addServer = try #require(settings.menu(.accounts).row("addServer")?.select)
        removeAll()
        addServer()
        #expect(settings.confirmation != nil)
        #expect(settings.adding != nil)

        settings.closed()

        #expect(settings.path.isEmpty)
        #expect(settings.confirmation == nil)
        #expect(settings.adding == nil)
        #expect(settings.seerrSignIn == nil)
        #expect(settings.textEdit == nil)
    }

    // MARK: Icons

    @Test func someonesPictureIsAPersonsAndAServersIconAnIcon() {
        let url = URL(string: "http://example.invalid/picture.png")

        #expect(SettingsIcon(.image(url, placeholder: "person.crop.circle"), isPerson: true) == .person(url, placeholder: "person.crop.circle"))
        #expect(SettingsIcon(.image(url, placeholder: "server.rack"), isPerson: false) == .image(url, placeholder: "server.rack"))
        #expect(SettingsIcon(.symbol("person.crop.circle"), isPerson: true) == .glyph("person.crop.circle"))
        #expect(SettingsIcon(picture: .symbol("film.stack"), isPerson: false) == nil)
    }
}
