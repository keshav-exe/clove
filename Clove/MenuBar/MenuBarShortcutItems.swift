import AppKit

/// The chosen tools as icons of their own in the menu bar.
///
/// macOS gives no way to move a status item, so the icons are slots, and
/// reordering changes which tool each slot shows.
@MainActor
final class MenuBarShortcutItems: NSObject {
    var onOpen: (MenuBarShortcut, NSStatusBarButton) -> Void = { _, _ in }

    /// Right to left, once macOS has placed them.
    private var slots: [NSStatusItem] = []
    private var settleTask: Task<Void, Never>?
    private var shown: [MenuBarShortcut] = []

    /// Returns whether icons were added. New ones land at the far left.
    @discardableResult
    func apply(_ shortcuts: [MenuBarShortcut]) -> Bool {
        guard shortcuts != shown else { return false }
        let grew = shortcuts.count > slots.count
        shown = shortcuts
        while slots.count > shortcuts.count {
            NSStatusBar.system.removeStatusItem(slots.removeLast())
        }
        while slots.count < shortcuts.count {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = freeName
            item.button?.target = self
            item.button?.action = #selector(open(_:))
            slots.append(item)
        }
        sortSlots()
        draw()
        settleTask?.cancel()
        guard grew else { return false }
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard let self, !Task.isCancelled else { return }
            sortSlots()
            draw()
        }
        return true
    }

    private func sortSlots() {
        guard let order = MenuBarHiding.leftToRight(slots.map(\.visiblePosition)) else { return }
        slots = order.reversed().map { slots[$0] }
    }

    private func draw() {
        for (slot, shortcut) in zip(slots, shown.reversed()) {
            guard let button = slot.button else { continue }
            button.image = NSImage(systemSymbolName: shortcut.symbol, accessibilityDescription: nil)
            button.toolTip = shortcut.title
            button.setAccessibilityLabel("Clove \(shortcut.title)")
        }
    }

    /// Slots trade places when sorted, so take the first name not in use.
    private var freeName: String {
        let taken = Set(slots.map(\.autosaveName))
        return (0...slots.count).lazy.map { "clove-shortcut-\($0)" }.first { !taken.contains($0) } ?? "clove-shortcut"
    }

    @objc
    private func open(_ sender: NSStatusBarButton) {
        guard let slot = slots.firstIndex(where: { $0.button === sender }) else { return }
        onOpen(shown[shown.count - 1 - slot], sender)
    }
}
