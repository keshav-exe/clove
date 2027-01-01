import AppKit

/// Listens for a click on the empty stretch of the menu bar left of the arrow,
/// where the hidden icons would be. Only while there are icons hidden.
@MainActor
final class MenuBarPeek {
    var onReveal: () -> Void = {}

    private var zones: [CGRect] = []
    private var monitors: [Any] = []

    func start(zones: [CGRect]) {
        stop()
        guard !zones.isEmpty else { return }
        self.zones = zones
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.handleClick() }
        }) {
            monitors.append(global)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    private func handleClick() {
        let pointer = NSEvent.mouseLocation
        guard zones.contains(where: { $0.contains(pointer) }), NSMenu.menuBarVisible() else { return }
        onReveal()
    }

    // MARK: - Menus in use

    /// Menus and panels hanging from the menu bar now. Bounds and layers need
    /// no permission to read; Clove's own windows don't count.
    static func hangingWindows() -> Set<CGWindowID> {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let own = Int(ProcessInfo.processInfo.processIdentifier)
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        // Window bounds count down from the top of the main screen.
        let bars = NSScreen.screens.map { screen in
            (frame: CGRect(x: screen.frame.minX, y: top - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height),
             height: screen.menuBarHeight)
        }
        return Set(list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  info[kCGWindowOwnerPID as String] as? Int != own,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary),
                  bars.contains(where: { MenuBarHiding.hangs(bounds, layer: layer, screen: $0.frame, barHeight: $0.height) })
            else { return nil }
            return id
        })
    }
}

extension NSScreen {
    /// Zero-height when the menu bar hides itself, so fall back to its usual size.
    var menuBarHeight: CGFloat {
        max(frame.maxY - visibleFrame.maxY, safeAreaInsets.top, NSStatusBar.system.thickness)
    }
}
