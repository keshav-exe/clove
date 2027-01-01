import AppKit
import SwiftUI

/// The search bar in the middle of the screen. Its window is made the first
/// time it opens, and nothing listens or runs while it's closed.
@MainActor
final class LauncherController: NSObject, NSWindowDelegate {
    var onOpenPage: (SidebarItem) -> Void = { _ in }
    var onCommand: (LauncherCommand) -> Void = { _ in }
    var onArrangement: (SavedArrangement) -> Void = { _ in }
    var iconsAreHidden: () -> Bool? = { nil }

    /// Where the pointer was at the last key press or opening.
    private static var restingPointer = CGPoint.zero
    static var pointerMoved: Bool { NSEvent.mouseLocation != restingPointer }

    private let model: AppModel
    private var launcher: LauncherModel?
    private var panel: LauncherPanel?
    private var keyMonitor: Any?

    init(model: AppModel) {
        self.model = model
    }

    var isShown: Bool { panel?.isVisible ?? false }

    func toggle() {
        isShown ? close() : show()
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        panel.orderOut(nil)
    }

    private func show() {
        InsertTarget.captureCurrent()
        let launcher = launcher ?? makeLauncher()
        let panel = panel ?? makePanel(launcher)
        launcher.prepare()
        place(panel)
        Self.restingPointer = NSEvent.mouseLocation
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let handled = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return handled ? nil : event
        }
        // A non-activating panel takes the keyboard and leaves your app active,
        // so closing it puts you right back.
        panel.makeKeyAndOrderFront(nil)
    }

    private func makeLauncher() -> LauncherModel {
        let launcher = LauncherModel(model: model)
        launcher.onClose = { [weak self] in self?.close() }
        launcher.onPage = { [weak self] in self?.onOpenPage($0) }
        launcher.onCommand = { [weak self] in self?.onCommand($0) }
        launcher.onArrangement = { [weak self] in self?.onArrangement($0) }
        launcher.onInsert = { SkillInserter.insert($0) }
        launcher.iconsAreHidden = { [weak self] in self?.iconsAreHidden() }
        self.launcher = launcher
        fitOnChange(launcher)
        return launcher
    }

    private func makePanel(_ launcher: LauncherModel) -> LauncherPanel {
        let panel = LauncherPanel()
        let root = LauncherView(launcher: launcher)
            .liquidGlass(radius: LauncherView.radius)
        let host = NSHostingView(rootView: root)
        host.safeAreaRegions = []
        host.sizingOptions = []
        panel.contentView = host
        panel.delegate = self
        self.panel = panel
        return panel
    }

    // MARK: - Size and place

    /// A fifth of the way down the screen you're on. The top edge stays put as
    /// results come and go.
    private func place(_ panel: NSPanel) {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { return }
        let height = currentHeight
        let top = area.maxY - area.height * 0.2
        panel.setFrame(CGRect(x: (area.midX - LauncherView.width / 2).rounded(), y: (top - height).rounded(), width: LauncherView.width, height: height), display: true)
        panel.invalidateShadow()
    }

    private var currentHeight: CGFloat {
        guard let launcher else { return LauncherView.barHeight }
        return LauncherView.height(rows: launcher.results.count, isEmptyResult: launcher.foundNothing)
    }

    private func fitOnChange(_ launcher: LauncherModel) {
        withObservationTracking {
            _ = launcher.results.count
            _ = launcher.foundNothing
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, let launcher = self.launcher else { return }
                self.fit()
                self.fitOnChange(launcher)
            }
        }
    }

    private func fit() {
        guard let panel, panel.isVisible, panel.frame.height != currentHeight else { return }
        var frame = panel.frame
        frame.origin.y = frame.maxY - currentHeight
        frame.size.height = currentHeight
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    // MARK: - Keys

    /// Clicking anywhere else closes it.
    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// Runs ahead of the text field, which would keep these keys to itself.
    private func handle(_ event: NSEvent) -> Bool {
        guard let launcher, let panel, panel.isKeyWindow else { return false }
        // Return and Esc belong to an input method while it's composing.
        if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        Self.restingPointer = NSEvent.mouseLocation
        let modifiers = KeyModifiers(cocoa: event.modifierFlags)

        switch event.keyCode {
        case 125: launcher.move(by: 1)
        case 126: launcher.move(by: -1)
        case 36, 76: launcher.run(copying: modifiers.contains(.option))
        case 48: launcher.move(by: modifiers.contains(.shift) ? -1 : 1)
        case 53:
            if launcher.query.isEmpty { close() } else { launcher.query = "" }
        default:
            let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if modifiers == .control, key == "n" {
                launcher.move(by: 1)
            } else if modifiers == .control, key == "p" {
                launcher.move(by: -1)
            } else if modifiers == .command, let number = Int(key), (1...LauncherSearch.limit).contains(number) {
                launcher.run(number: number)
            } else if modifiers == .command, key == "w" {
                close()
            } else if modifiers == .command, key == "," {
                close()
                onCommand(.settings)
            } else {
                return false
            }
        }
        return true
    }
}

private final class LauncherPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: LauncherView.width, height: LauncherView.barHeight),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        // Hiding Clove (⌘H) hides its windows, not this.
        canHide = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
        title = "Clove Search"
    }
}
