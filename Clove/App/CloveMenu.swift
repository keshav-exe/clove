import AppKit

/// Clove's menu, short like any menu bar app's: search, the panel, your tools,
/// and the rest under More. Opened by the menu bar icon, or a right click on
/// the notch.
@MainActor
final class CloveMenu: NSObject, NSMenuDelegate {
    var onSearch: () -> Void = {}
    var onOpenPanel: () -> Void = {}
    var onToggleIcons: () -> Void = {}
    var onShow: (SidebarItem) -> Void = { _ in }
    var onSettings: () -> Void = {}
    var onCheckForUpdates: () -> Void = {}
    var onQuit: () -> Void = {}
    /// These are read when the menu opens, so what it shows is always current.
    var searchShortcut: () -> KeyChord? = { nil }
    var panelShortcut: () -> KeyChord? = { nil }
    var shortcuts: () -> [MenuBarShortcut] = { [] }
    /// Whether the hidden icons are out of sight, or nil with the arrow off.
    var iconsAreHidden: () -> Bool? = { nil }
    /// Small counts beside a row, like the sidebar's badges.
    var badge: (SidebarItem) -> String? = { _ in nil }

    /// Built fresh each time it opens. The status item attaches it directly.
    let menu = NSMenu()

    override init() {
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    /// Pops up at a point on screen, in global coordinates.
    func popUp(at location: CGPoint) {
        menu.popUp(positioning: nil, at: location, in: nil)
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let search = add("Search Clove…", symbol: "magnifyingglass", to: menu, action: #selector(openSearch))
        show(searchShortcut(), on: search)
        let panel = add("Open Panel", symbol: "macwindow", to: menu, action: #selector(openPanel))
        show(panelShortcut(), on: panel)

        let pages = ClovePage.menu(for: shortcuts())
        menu.addItem(.separator())
        pages.main.forEach { show($0, in: menu) }
        let more = NSMenu()
        more.autoenablesItems = false
        pages.more.forEach { show($0, in: more) }
        let entry = menu.addItem(withTitle: "More", action: nil, keyEquivalent: "")
        entry.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
        entry.submenu = more

        if let hidden = iconsAreHidden() {
            menu.addItem(.separator())
            add(hidden ? "Show Hidden Icons" : "Hide Icons", symbol: hidden ? "chevron.left" : "chevron.right", to: menu, action: #selector(toggleIcons))
        }

        menu.addItem(.separator())
        let settings = add("Settings…", symbol: "gearshape", to: menu, action: #selector(openSettings))
        settings.keyEquivalent = ","
        add("Check for Updates…", symbol: "arrow.down.circle", to: menu, action: #selector(checkForUpdates))
        menu.addItem(.separator())
        let quit = add("Quit Clove", symbol: nil, to: menu, action: #selector(quit))
        quit.keyEquivalent = "q"
    }

    /// A global shortcut, drawn by AppKit on the right like any menu shortcut.
    private func show(_ chord: KeyChord?, on entry: NSMenuItem) {
        guard let chord, let key = chord.menuKeyEquivalent else { return }
        entry.keyEquivalent = key
        entry.keyEquivalentModifierMask = chord.modifiers.cocoaFlags
    }

    private func show(_ page: ClovePage, in menu: NSMenu) {
        let entry = add(page.title, symbol: page.symbol, to: menu, action: #selector(showDestination(_:)))
        entry.representedObject = MenuDestination(page.destination)
        if let badge = badge(page.destination) {
            entry.badge = NSMenuItemBadge(string: badge)
        }
    }

    @discardableResult
    private func add(_ title: String, symbol: String?, to menu: NSMenu, action: Selector) -> NSMenuItem {
        let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        entry.target = self
        if let symbol {
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return entry
    }

    // MARK: - Actions

    @objc
    private func openSearch() {
        onSearch()
    }

    @objc
    private func toggleIcons() {
        onToggleIcons()
    }

    @objc
    private func openPanel() {
        onOpenPanel()
    }

    @objc
    private func showDestination(_ sender: NSMenuItem) {
        guard let destination = sender.representedObject as? MenuDestination else { return }
        onShow(destination.item)
    }

    @objc
    private func openSettings() {
        onSettings()
    }

    @objc
    private func checkForUpdates() {
        onCheckForUpdates()
    }

    @objc
    private func quit() {
        onQuit()
    }
}

/// `representedObject` needs a class.
private final class MenuDestination: NSObject {
    let item: SidebarItem

    init(_ item: SidebarItem) {
        self.item = item
    }
}
