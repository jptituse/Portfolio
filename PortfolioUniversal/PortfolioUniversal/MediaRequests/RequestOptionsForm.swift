import PortfolioSharedUI

/// Request's choices (`MovieRequestOptionsViewModel.menu`, the TV's panel), as a form lays them out with
/// each platform's own controls (`RequestOptionsView`): the version side by side, each of Advanced's
/// submenus (server, quality profile, root folder, language profile) a pop-up menu, and a show's seasons
/// or a collection's movies a list to check, in place of the submenu the TV pushes in.
struct RequestOptionsForm {
    let sections: [Section]

    struct Section: Identifiable {
        let id: String
        let header: String?
        let rows: [Row]
    }

    enum Row: Identifiable {
        /// One of a few choices, side by side: Standard or 4K.
        case segmented(id: String, choices: [PlayerMenu.Item])
        /// One of a submenu's choices, as a pop-up menu titled by the row that opens it.
        case picker(PlayerMenu.Item, choices: [PlayerMenu.Item])
        /// Something picked or not, checked while it is: All Seasons, a season, All Movies, a movie.
        case check(PlayerMenu.Item)

        var id: String {
            switch self {
            case .segmented(let id, _): id
            case .picker(let item, _), .check(let item): item.id
            }
        }
    }

    init(_ menu: PlayerMenu) {
        var sections: [Section] = []
        for section in menu.sections {
            if !section.items.isEmpty, section.items.allSatisfy(Self.isChoice) {
                sections.append(Section(id: section.id, header: section.header, rows: [.segmented(id: section.id, choices: section.items)]))
                continue
            }
            var rows: [Row] = []
            for item in section.items {
                switch item.kind {
                case .submenu(let submenu):
                    let choices = submenu.sections.flatMap(\.items)
                    if choices.contains(where: Self.isToggle) {
                        // A list to check is a section of its own, titled by the row that opened it.
                        if !rows.isEmpty { sections.append(Section(id: section.id, header: section.header, rows: rows)) }
                        rows = []
                        sections.append(Section(id: item.id, header: item.title, rows: choices.map(Row.check)))
                    } else {
                        rows.append(.picker(item, choices: choices))
                    }
                case .toggle, .choice:
                    rows.append(.check(item))
                case .button:
                    break
                }
            }
            if !rows.isEmpty { sections.append(Section(id: section.id, header: section.header, rows: rows)) }
        }
        self.sections = sections
    }

    /// What a choice says in a pop-up menu: its title, then what more there is to say of it, as a
    /// folder's free space.
    static func label(of choice: PlayerMenu.Item) -> String {
        guard let detail = choice.detail else { return choice.title }
        return "\(choice.title) · \(detail)"
    }

    /// The choice made among `choices`, if any.
    static func chosen(among choices: [PlayerMenu.Item]) -> PlayerMenu.Item? {
        choices.first { isChoice($0) && $0.isChecked }
    }

    private static func isChoice(_ item: PlayerMenu.Item) -> Bool {
        if case .choice = item.kind { true } else { false }
    }

    private static func isToggle(_ item: PlayerMenu.Item) -> Bool {
        if case .toggle = item.kind { true } else { false }
    }
}
