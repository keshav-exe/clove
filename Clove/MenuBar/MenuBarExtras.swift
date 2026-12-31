import AppKit

/// Everything optional Clove adds to the menu bar: the show more arrow and the
/// tool icons. Follows Settings on its own, in both access modes. With both
/// off it owns no status items and does no work.
@MainActor
final class MenuBarExtras {
    var onOpen: (MenuBarShortcut, NSStatusBarButton) -> Void = { _, _ in }

    private let settings: SettingsStore
    private var shortcuts: MenuBarShortcutItems?
    private var shelf: MenuBarShelf?
    private var lastMode: AccessMode?
    private var hadIcon: Bool?
    private var shelfTask: Task<Void, Never>?

    init(settings: SettingsStore) {
        self.settings = settings
    }

    /// Whether icons are out of sight, or nil with the arrow off.
    var iconsAreHidden: Bool? { shelf?.isCollapsed }

    func toggleIcons() {
        shelf?.toggle()
    }

    /// Applies the settings now and whenever they change.
    func start() {
        withObservationTracking {
            apply()
        } onChange: { [weak self] in
            Task { @MainActor in self?.start() }
        }
    }

    private func apply() {
        let ready = settings.hasCompletedOnboarding
        let chosen = ready ? settings.menuBarShortcuts : []
        let mode = settings.accessMode

        // Before the arrow, so on first use they sit to its right, in view.
        var addedIcons = false
        if !chosen.isEmpty || shortcuts != nil {
            let items = shortcuts ?? MenuBarShortcutItems()
            items.onOpen = { [weak self] in self?.onOpen($0, $1) }
            addedIcons = items.apply(chosen)
            shortcuts = chosen.isEmpty ? nil : items
        }
        if let lastMode, lastMode != mode { addedIcons = true }
        lastMode = mode
        if hadIcon == false, settings.showsMenuBarIcon { addedIcons = true }
        hadIcon = settings.showsMenuBarIcon

        applyShelf(isOn: ready && settings.menuBarHidesIcons, autoHide: settings.menuBarAutoHide, reveal: settings.menuBarReveal, addedIcons: addedIcons)
    }

    private func applyShelf(isOn: Bool, autoHide: MenuBarAutoHide, reveal: MenuBarReveal, addedIcons: Bool) {
        shelfTask?.cancel()
        guard isOn else {
            guard let shelf else { return }
            shelf.remove()
            self.shelf = nil
            // Turned on again, it starts with every icon in view.
            settings.menuBarCollapsed = false
            return
        }
        if let shelf {
            shelf.autoHide = autoHide
            shelf.reveal = reveal
            // A new icon lands at the far left, behind the divider. Show it.
            if addedIcons, shelf.isCollapsed { shelf.expand() }
            return
        }
        // Icons made in the same moment can land in any order, and Clove's own
        // belong right of the arrow. Let them settle first.
        shelfTask = Task { [weak self] in
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard !Task.isCancelled else { return }
            self?.makeShelf()
        }
    }

    private func makeShelf() {
        let shelf = MenuBarShelf()
        shelf.autoHide = settings.menuBarAutoHide
        shelf.reveal = settings.menuBarReveal
        shelf.onChange = { [weak self] in self?.settings.menuBarCollapsed = $0 }
        shelf.onSettings = { SettingsOpener.openMenuBar() }
        self.shelf = shelf
        if settings.menuBarCollapsed { shelf.collapseSoon() }
    }
}
