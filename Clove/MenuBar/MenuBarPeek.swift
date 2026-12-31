import AppKit

/// What shows the hidden icons for a moment, besides the arrow.
enum MenuBarReveal: String, CaseIterable, Identifiable, Sendable {
    case hover
    case click
    case arrow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hover: "Pointing at the empty menu bar"
        case .click: "Clicking the empty menu bar"
        case .arrow: "Only the arrow"
        }
    }
}

/// Watches the empty stretch of the menu bar left of the arrow, where the
/// hidden icons would be. It only listens while icons are hidden.
@MainActor
final class MenuBarPeek {
    var onReveal: () -> Void = {}

    private var zones: [CGRect] = []
    private var monitors: [Any] = []
    private var dwell: Task<Void, Never>?

    func start(_ reveal: MenuBarReveal, zones: [CGRect]) {
        stop()
        guard reveal != .arrow, !zones.isEmpty else { return }
        self.zones = zones
        let events: NSEvent.EventTypeMask = reveal == .hover ? [.mouseMoved, .leftMouseDown] : .leftMouseDown
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            let isClick = event.type == .leftMouseDown
            MainActor.assumeIsolated { self?.handle(isClick: isClick) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            let isClick = event.type == .leftMouseDown
            MainActor.assumeIsolated { self?.handle(isClick: isClick) }
            return event
        }) {
            monitors.append(local)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        dwell?.cancel()
        dwell = nil
    }

    private var isInZone: Bool {
        let pointer = NSEvent.mouseLocation
        return zones.contains { $0.contains(pointer) }
    }

    private func handle(isClick: Bool) {
        guard isInZone, NSMenu.menuBarVisible() else {
            dwell?.cancel()
            dwell = nil
            return
        }
        if isClick {
            onReveal()
        } else if dwell == nil, NSEvent.pressedMouseButtons == 0 {
            // A pointer only passing through shouldn't open anything.
            dwell = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard let self, !Task.isCancelled else { return }
                dwell = nil
                if isInZone { onReveal() }
            }
        }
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
