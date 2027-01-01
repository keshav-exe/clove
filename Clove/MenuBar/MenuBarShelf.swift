import AppKit

/// The show more / show less arrow. Icons left of its divider hide when the
/// divider widens and fills the bar. Nothing else is touched, so expanding,
/// removing the shelf, or quitting always brings every icon back.
@MainActor
final class MenuBarShelf: NSObject {
    /// What went wrong last time, for Settings.
    @MainActor
    @Observable
    final class Status {
        static let shared = Status()
        var problem: MenuBarHiding.Problem?
    }

    private(set) var isCollapsed = false
    /// Keeps the icons out while you're choosing which ones to tuck away.
    var isHeldOpen = false {
        didSet {
            guard isHeldOpen != oldValue else { return }
            if isHeldOpen {
                expand()
            } else {
                collapse()
            }
        }
    }
    var onSettings: () -> Void = {}

    /// Left to right: the divider, any spacers, the arrow.
    private var items: [NSStatusItem]
    private var separator: NSStatusItem { items[0] }
    private var arrow: NSStatusItem { items[items.count - 1] }
    private var spacers: ArraySlice<NSStatusItem> { items.dropFirst().dropLast() }
    private var checkTask: Task<Void, Never>?
    private let peekWatcher = MenuBarPeek()
    /// Runs while the icons are out, to tuck them away once you're done.
    private var revealTask: Task<Void, Never>?
    private var screenObserver: (any NSObjectProtocol)?

    override init() {
        // Each new item usually lands left of the last, so start from the arrow.
        let names = ["clove-arrow"] + (0..<Self.spacersNeeded).map { "clove-spacer-\($0)" } + ["clove-divider"]
        items = names.map { name in
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = name
            return item
        }.reversed()
        super.init()
        dress()
        peekWatcher.onReveal = { [weak self] in self?.reveal() }
        checkTask = Task { [weak self] in
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard !Task.isCancelled else { return }
            self?.arrange()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    func remove() {
        checkTask?.cancel()
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        expand()
        items.forEach(NSStatusBar.system.removeStatusItem)
        Status.shared.problem = nil
    }

    // MARK: - Hiding

    /// Collapses once the bar has settled, as at launch.
    func collapseSoon() {
        checkTask?.cancel()
        checkTask = Task { [weak self] in
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard !Task.isCancelled else { return }
            self?.collapse()
        }
    }

    @discardableResult
    func collapse() -> Bool {
        guard !isCollapsed else { return true }
        guard !isHeldOpen else { return false }
        endReveal()
        arrange()
        let arrowX = arrow.position
        let separatorX = separator.position
        guard MenuBarHiding.canCollapse(arrow: arrowX, separator: separatorX), let arrowX, let separatorX else {
            Status.shared.problem = .dividerMisplaced
            return false
        }
        Status.shared.problem = nil
        isCollapsed = true
        drawArrow()
        watchForPeek()

        guard #available(macOS 27, *) else {
            // Before macOS 27 an item can be any width, so one is plenty.
            separator.length = 10_000
            return true
        }
        let length = MenuBarHiding.collapsedLength(for: Self.screens)
        separator.length = length
        for spacer in spacers where MenuBarHiding.isUsable(spacer: spacer.position, arrow: arrowX, separator: separatorX) {
            spacer.length = length
        }
        checkTask?.cancel()
        checkTask = Task { [weak self] in
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard !Task.isCancelled else { return }
            self?.checkCollapse()
        }
        return true
    }

    func expand() {
        checkTask?.cancel()
        peekWatcher.stop()
        endReveal()
        separator.length = NSStatusItem.variableLength
        spacers.forEach { $0.length = 0 }
        isCollapsed = false
        drawArrow()
    }

    // MARK: - Showing

    private func watchForPeek() {
        guard let button = arrow.button, let window = button.window, let screen = window.screen else { return }
        let arrowFromRight = screen.frame.maxX - window.frame.minX
        peekWatcher.start(zones: NSScreen.screens.compactMap { screen in
            MenuBarHiding.peekZone(
                screen: screen.frame, barHeight: screen.menuBarHeight,
                notchRight: screen.auxiliaryTopRightArea?.minX, arrowFromRight: arrowFromRight
            )
        })
    }

    /// Brings the icons out. They tuck themselves away once the pointer has
    /// left the bar and none of their menus is open.
    func reveal() {
        guard isCollapsed else { return }
        let alreadyOpen = MenuBarPeek.hangingWindows()
        expand()
        revealTask = Task { [weak self] in
            var left: ContinuousClock.Instant?
            while true {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                if Self.isPointerInMenuBar || !MenuBarPeek.hangingWindows().isSubset(of: alreadyOpen) {
                    left = nil
                } else if let since = left {
                    guard ContinuousClock.now - since >= MenuBarHiding.linger else { continue }
                    collapse()
                    return
                } else {
                    left = .now
                }
            }
        }
    }

    private func endReveal() {
        revealTask?.cancel()
        revealTask = nil
    }

    /// The divider goes out of sight with the icons it hides. If it's still
    /// showing, or the arrow isn't, put everything back.
    private func checkCollapse() {
        guard isCollapsed else { return }
        let dividerShows = separator.isShowing
        guard dividerShows || !arrow.isShowing else { return }
        // A full-screen app or a sleeping display covers the whole bar, which
        // says nothing about whether hiding worked.
        guard dividerShows || NSMenu.menuBarVisible() else { return }
        expand()
        Status.shared.problem = .didNotHide
    }

    private func screensChanged() {
        guard isCollapsed || revealTask != nil else { return }
        expand()
        collapseSoon()
    }

    // MARK: - Arrow

    /// Gives each item its job by where it is, so the divider is always left of
    /// the arrow, even after one is dragged past the other.
    private func arrange() {
        guard !isCollapsed, let order = MenuBarHiding.leftToRight(items.map(\.visiblePosition)),
              order != Array(items.indices) else { return }
        items = order.map { items[$0] }
        dress()
    }

    private func dress() {
        for item in items {
            item.button?.image = nil
            item.button?.toolTip = nil
            item.button?.target = nil
            item.button?.action = nil
            item.button?.appearsDisabled = false
            item.button?.setAccessibilityElement(item === separator || item === arrow)
        }
        spacers.forEach { $0.length = 0 }
        separator.length = NSStatusItem.variableLength
        separator.button?.image = Self.hairline
        separator.button?.appearsDisabled = true
        separator.button?.toolTip = "Icons left of this line tuck away"
        separator.button?.setAccessibilityLabel("Divider for hidden icons")
        arrow.length = NSStatusItem.variableLength
        arrow.button?.target = self
        arrow.button?.action = #selector(handleClick)
        arrow.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        drawArrow()
    }

    private func drawArrow() {
        let title = isCollapsed ? "Show hidden" : "Tuck away"
        arrow.button?.image = NSImage(systemSymbolName: isCollapsed ? "chevron.left" : "chevron.right", accessibilityDescription: nil)
        arrow.button?.toolTip = title
        arrow.button?.setAccessibilityLabel("\(title) menu bar icons")
    }

    @objc
    private func handleClick() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
        } else {
            toggle()
        }
    }

    @objc
    func toggle() {
        if isCollapsed {
            reveal()
        } else if !collapse() {
            showMenu()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if let problem = Status.shared.problem {
            menu.addItem(withTitle: problem.title, action: nil, keyEquivalent: "").isEnabled = false
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Choose Icons…", action: #selector(openSettings), keyEquivalent: "").target = self
        // Attached only while it shows, so a left click stays free for the arrow.
        arrow.menu = menu
        arrow.button?.performClick(nil)
        arrow.menu = nil
    }

    @objc
    private func openSettings() {
        onSettings()
    }

    /// Just enough to see where the hidden ones start, while they're out.
    private static let hairline: NSImage = {
        let image = NSImage(size: NSSize(width: 1, height: 14), flipped: false) { rect in
            NSColor.black.withAlphaComponent(0.45).setFill()
            rect.fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    // MARK: - Reading the bar

    /// Where the line and the arrow are, measured from the top left of the
    /// main screen. Nil while they're hidden, when positions are stale.
    var marks: (line: CGRect, arrow: CGRect)? {
        guard !isCollapsed, let line = separator.button?.window?.frame, let arrow = arrow.button?.window?.frame, line.minX < arrow.minX else { return nil }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let flipped = { (rect: CGRect) in CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height) }
        return (flipped(line), flipped(arrow))
    }

    private static var screens: [MenuBarHiding.Screen] {
        NSScreen.screens.map { screen in
            MenuBarHiding.Screen(
                width: screen.frame.width,
                iconRoom: screen.auxiliaryTopRightArea?.width ?? screen.frame.width
            )
        }
    }

    private static var spacersNeeded: Int {
        guard #available(macOS 27, *) else { return 0 }
        return MenuBarHiding.spacerCount(for: screens)
    }

    private static var isPointerInMenuBar: Bool {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.contains { NSMouseInRect(pointer, $0.frame, false) && pointer.y >= $0.frame.maxY - $0.menuBarHeight }
    }
}

extension NSStatusItem {
    /// The left edge on screen, or nil before macOS places it.
    var position: CGFloat? { button?.window?.frame.minX }
    var isShowing: Bool { button?.window?.occlusionState.contains(.visible) ?? false }
    /// Hidden items report where they used to be.
    var visiblePosition: CGFloat? { isShowing ? position : nil }
}

extension MenuBarHiding.Problem {
    var title: String {
        switch self {
        case .dividerMisplaced: "The line is on the wrong side of the arrow"
        case .didNotHide: "macOS kept the icons in view"
        }
    }

    var advice: String {
        switch self {
        case .dividerMisplaced: "Hold ⌘ and drag the line to the left of the arrow"
        case .didNotHide: "There may be too much room on this display, so Clove put everything back"
        }
    }
}
