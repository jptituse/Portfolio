#if os(iOS)
import PortfolioSharedUI
import SwiftUI
import UIKit

/// One of the player's menu buttons on iPhone and iPad: UIKit's own glass button showing its menu, which
/// says as its menu shows and goes (`isOpen`), so the controls stay up under it (the owner's ask).
/// SwiftUI's `Menu` says neither. Its menu is what `PlayerMenuContentView` lists, as UIKit's elements:
/// each section under its header, a choice or a toggle checked while it's chosen or on, and a submenu
/// with what's chosen in it under its name.
///
/// It fills the frame it's given, which `PlayerMenusView` takes from the SwiftUI button it stands in
/// for, so it's the very size of the player's other buttons.
struct PlayerMenuButton: UIViewRepresentable {
    let menu: PlayerMenu
    let symbol: String
    let choose: (PlayerMenu.Item) -> Void
    let isOpen: (Bool) -> Void

    func makeUIView(context: Context) -> MenuButton {
        let button = MenuButton(type: .system)
        var configuration = UIButton.Configuration.glass()
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero
        configuration.baseForegroundColor = .white
        configuration.preferredSymbolConfigurationForImage = Metrics.symbolConfiguration
        button.configuration = configuration
        button.showsMenuAsPrimaryAction = true
        return button
    }

    func updateUIView(_ button: MenuButton, context: Context) {
        button.configuration?.image = UIImage(systemName: symbol)
        button.menu = Self.menu(menu, isSubmenu: false, choose: choose)
        button.isOpen = isOpen
        button.accessibilityLabel = menu.title
        button.accessibilityIdentifier = "player.menu.\(menu.id)"
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MenuButton, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    /// `menu` as UIKit's menu: a submenu's header naming it again is left out, as its button names it.
    static func menu(_ menu: PlayerMenu, isSubmenu: Bool, choose: @escaping (PlayerMenu.Item) -> Void) -> UIMenu {
        let sections = menu.sections.map { section in
            let header = section.header.flatMap { isSubmenu && $0 == menu.title ? nil : $0 }
            return UIMenu(title: header ?? "", options: .displayInline, children: section.items.map { element(for: $0, choose: choose) })
        }
        return UIMenu(children: sections)
    }

    private static func element(for item: PlayerMenu.Item, choose: @escaping (PlayerMenu.Item) -> Void) -> UIMenuElement {
        switch item.kind {
        case .submenu where item.isSearch:
            // Opens its sheet.
            UIAction(title: item.title, subtitle: item.detail, attributes: item.isEnabled ? [] : .disabled) { _ in choose(item) }
        case .submenu(let submenu):
            UIMenu(title: item.title, subtitle: item.detail, children: menu(submenu, isSubmenu: true, choose: choose).children)
        case .choice, .toggle, .button:
            UIAction(
                title: item.title,
                subtitle: item.detail,
                attributes: item.isEnabled ? [] : .disabled,
                state: item.isChecked ? .on : .off
            ) { _ in choose(item) }
        }
    }

    /// A button that says as its menu shows and goes.
    final class MenuButton: UIButton {
        var isOpen: ((Bool) -> Void)?

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willDisplayMenuFor configuration: UIContextMenuConfiguration,
            animator: (any UIContextMenuInteractionAnimating)?
        ) {
            super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
            isOpen?(true)
        }

        override func contextMenuInteraction(
            _ interaction: UIContextMenuInteraction,
            willEndFor configuration: UIContextMenuConfiguration,
            animator: (any UIContextMenuInteractionAnimating)?
        ) {
            super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
            isOpen?(false)
        }
    }
}

extension PlayerMenuButton {
    struct Metrics {
        /// Its symbol as the player's SwiftUI buttons draw theirs, at body's size, large.
        static let symbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body, scale: .large)
    }
}
#endif
