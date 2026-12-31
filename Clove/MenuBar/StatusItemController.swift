import AppKit

/// Clove's menu bar icon. Any click opens the menu, the system's own way: on
/// the press, so you can drag to an item and let go.
@MainActor
final class StatusItemController {
    private let item: NSStatusItem

    var button: NSStatusBarButton? {
        item.button
    }

    init(menu: CloveMenu) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "clove-menu"
        item.menu = menu.menu
        configureButton()
    }

    func remove() {
        NSStatusBar.system.removeStatusItem(item)
    }

    private func configureButton() {
        guard let button else { return }
        let image = NSImage(resource: .menuBarIcon)
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        button.image = image
        button.imagePosition = .imageOnly
        button.toolTip = "Clove"
        button.setAccessibilityLabel("Clove")
    }

    /// A live number beside the icon, in the menu bar's own font with steady
    /// digits so it doesn't jiggle as it changes. Nil goes back to the icon alone.
    func setStat(_ reading: (text: String, spoken: String)?) {
        guard let button else { return }
        if let reading, !reading.text.isEmpty {
            button.attributedTitle = NSAttributedString(
                string: " " + reading.text,
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)]
            )
            button.imagePosition = .imageLeading
            button.setAccessibilityLabel("Clove, \(reading.spoken)")
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel(reading.map { "Clove, \($0.spoken)" } ?? "Clove")
        }
    }
}
