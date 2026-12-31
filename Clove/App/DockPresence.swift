import AppKit

/// Decides when Clove is in the Dock: while one of its windows is open,
/// minimized ones included, and not otherwise. Any window counts (the main
/// one, Settings, an editor, an update), so it looks at the windows
/// themselves each time one opens or closes, rather than keeping track.
@MainActor
final class DockPresence {
    /// Stay in the Dock even with every window closed.
    var isPermanent = false {
        didSet { if isPermanent != oldValue { setNeedsUpdate() } }
    }
    private var isScheduled = false
    private var observers: [any NSObjectProtocol] = []

    func start() {
        guard observers.isEmpty else { return }
        let names = [
            NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
            .libraryWindowVisibilityDidChange,
        ]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setNeedsUpdate() }
            }
        }
        setNeedsUpdate()
    }

    /// Looks a moment later: a closing window is still on screen while it says so.
    func setNeedsUpdate() {
        guard !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.isScheduled = false
                self?.update()
            }
        }
    }

    private func update() {
        let hasWindow = NSApp.windows.contains(where: Self.counts)
        let next: NSApplication.ActivationPolicy = hasWindow || isPermanent ? .regular : .accessory
        if NSApp.activationPolicy() != next {
            NSApp.setActivationPolicy(next)
            if next == .regular { NSApp.activate() }
        }
        // The last window is gone: go back to the app you were in, instead of
        // leaving Clove in front with nothing to type into.
        if !hasWindow, NSApp.isActive, NSApp.keyWindow == nil, let previous = InsertTarget.application, !previous.isTerminated {
            NSApp.yieldActivation(to: previous)
            previous.activate(from: .current)
        }
    }

    /// A real window, open or minimized. Not the island, the panel, or a menu bar icon.
    static func counts(_ window: NSWindow) -> Bool {
        (window.isVisible || window.isMiniaturized) && window.styleMask.contains(.titled) && !(window is NSPanel)
    }
}
