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
    /// Nothing's been chosen to tuck away, so there's nothing to show or hide.
    private var isEmpty = false
    /// Keeps the icons out while you're choosing which ones to tuck away.
    var isHeldOpen = false {
        didSet {
            guard isHeldOpen != oldValue else { return }
            if isHeldOpen {
                expand()
            } else {
                collapseSoon(after: .zero)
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
    func collapseSoon(after delay: Duration = MenuBarHiding.settle) {
        checkTask?.cancel()
        checkTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.tuckAway()
        }
    }

    /// Lines everything up, then collapses. With nothing left of the arrow it
    /// stays as it is, and the arrow leads to choosing some icons.
    private func tuckAway() async {
        guard !isCollapsed, !isHeldOpen else { return }
        await lineUp()
        guard !Task.isCancelled, !isCollapsed, !isHeldOpen else { return }
        if AccessibilityAccess.isGranted, let line = marks?.line {
            let icons = await MenuBarIcons.all()
            guard !Task.isCancelled, !isCollapsed, !isHeldOpen else { return }
            isEmpty = !icons.contains { $0.frame.midX < line.minX }
        } else {
            isEmpty = false
        }
        drawArrow()
        if isEmpty {
            endReveal()
            Status.shared.problem = nil
        } else {
            collapse()
        }
    }

    /// Pulls Clove's items together, so whatever's left of the arrow is what hides.
    func lineUp() async {
        guard !isCollapsed else { return }
        for _ in items {
            arrange()
            let frames = items.compactMap(\.barFrame)
            guard frames.count == items.count, let stray = MenuBarHiding.stray(frames) else { return }
            // Never while you're dragging something yourself.
            guard AccessibilityAccess.isGranted, NSEvent.pressedMouseButtons == 0 else { return }
            await MenuBarDrag.drag(
                from: CGPoint(x: frames[stray].midX, y: frames[stray].midY),
                to: CGPoint(x: frames[stray + 1].minX - 2, y: frames[stray + 1].midY)
            )
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard !Task.isCancelled else { return }
        }
    }

    @discardableResult
    private func collapse() -> Bool {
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
        let frames = items.compactMap(\.barFrame)
        Status.shared.problem = MenuBarHiding.stray(frames) != nil && !AccessibilityAccess.isGranted ? .iconsBetween : nil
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
        isEmpty = false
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
                    // Not in this task, which collapsing ends.
                    collapseSoon(after: .zero)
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
        let title = isEmpty ? "Choose icons to tuck away" : isCollapsed ? "Show hidden menu bar icons" : "Tuck away menu bar icons"
        arrow.button?.image = NSImage(systemSymbolName: isCollapsed || isEmpty ? "chevron.left" : "chevron.right", accessibilityDescription: nil)
        arrow.button?.toolTip = title
        arrow.button?.setAccessibilityLabel(title)
        arrow.button?.appearsDisabled = isEmpty
        // A line with nothing behind it is only clutter, unless you're choosing.
        separator.button?.image = isEmpty && !isHeldOpen ? nil : Self.hairline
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
            return
        }
        checkTask?.cancel()
        checkTask = Task { [weak self] in
            // Looks again first: an icon may have turned up since.
            await self?.tuckAway()
            guard let self, !Task.isCancelled, !isCollapsed else { return }
            if isEmpty { onSettings() } else { showMenu() }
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
        guard !isCollapsed, let line = separator.barFrame, let arrow = arrow.barFrame, line.minX < arrow.minX else { return nil }
        return (line, arrow)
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
    /// The whole item, measured from the top left of the main screen, the way
    /// Accessibility and the pointer are. Nil while it's hidden.
    @MainActor
    var barFrame: CGRect? {
        guard isShowing, let frame = button?.window?.frame else { return nil }
        return CGRect(x: frame.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - frame.maxY, width: frame.width, height: frame.height)
    }
    var isShowing: Bool { button?.window?.occlusionState.contains(.visible) ?? false }
    /// Hidden items report where they used to be.
    var visiblePosition: CGFloat? { isShowing ? position : nil }
}

extension MenuBarHiding.Problem {
    var title: String {
        switch self {
        case .dividerMisplaced: "The line is on the wrong side of the arrow"
        case .didNotHide: "macOS kept the icons in view"
        case .iconsBetween: "Some icons sit between the line and the arrow"
        }
    }

    var advice: String {
        switch self {
        case .dividerMisplaced: "Hold ⌘ and drag the line to the left of the arrow"
        case .didNotHide: "There may be too much room on this display, so Clove put everything back"
        case .iconsBetween: "Allow Accessibility and Clove lines them up, or hold ⌘ and drag them left of the line"
        }
    }
}
