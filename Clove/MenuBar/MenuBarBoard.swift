@preconcurrency import ApplicationServices
import AppKit
import Observation

/// Another app's icon in the menu bar.
struct MenuBarIcon: Identifiable, Equatable, Sendable {
    /// The app, and which of its icons this is.
    let id: String
    let pid: pid_t
    let name: String
    let frame: CGRect
    var isTucked: Bool
}

/// The icons in your menu bar, for choosing which ones to tuck away. It reads
/// them while Settings shows them, and moves one by ⌘-dragging it across the
/// line for you: macOS has no other way, and remembers where it lands.
@MainActor
@Observable
final class MenuBarBoard {
    static let shared = MenuBarBoard()

    private(set) var icons: [MenuBarIcon] = []
    private(set) var hasLoaded = false
    /// The icon on its way across.
    private(set) var moving: String?
    /// macOS put the last one back: some icons can't be moved.
    private(set) var refused: String?

    @ObservationIgnored weak var shelf: MenuBarShelf? {
        didSet { if isOpen { refreshSoon() } }
    }
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var task: Task<Void, Never>?

    func open() {
        isOpen = true
        refreshSoon()
    }

    func close() {
        isOpen = false
        task?.cancel()
        shelf?.isHeldOpen = false
        refused = nil
    }

    /// Brings every icon out, waits for macOS to lay them out, and looks.
    func refreshSoon() {
        task?.cancel()
        shelf?.isHeldOpen = isOpen
        guard shelf != nil, AccessibilityAccess.isGranted else {
            icons = []
            return
        }
        task = Task { [weak self] in
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard !Task.isCancelled else { return }
            await self?.read()
        }
    }

    func toggle(_ icon: MenuBarIcon) {
        guard moving == nil, let marks = shelf?.marks else { return }
        moving = icon.id
        refused = nil
        let target = Self.destination(for: icon, line: marks.line, arrow: marks.arrow)
        task?.cancel()
        task = Task { [weak self] in
            await MenuBarDrag.drag(from: CGPoint(x: icon.frame.midX, y: icon.frame.midY), to: target)
            try? await Task.sleep(for: MenuBarHiding.settle)
            guard let self else { return }
            await read()
            if icons.first(where: { $0.id == icon.id })?.isTucked == icon.isTucked { refused = icon.name }
            moving = nil
        }
    }

    /// Just past the line to tuck it away, just past the arrow to bring it back.
    nonisolated static func destination(for icon: MenuBarIcon, line: CGRect, arrow: CGRect) -> CGPoint {
        CGPoint(x: icon.isTucked ? arrow.maxX + 4 : line.minX - 4, y: line.midY)
    }

    private func read() async {
        let found = await MenuBarIcons.all()
        guard !Task.isCancelled, let marks = shelf?.marks else { return }
        icons = found.map { icon in
            var icon = icon
            icon.isTucked = icon.frame.midX < marks.line.midX
            return icon
        }
        hasLoaded = true
    }
}

enum MenuBarIcons {
    /// macOS's own: the clock and Control Center stay where they are.
    private static let system: Set<String> = ["com.apple.MenuBarAgent", "com.apple.controlcenter", "com.apple.accessibility.AXVisualSupportAgent"]

    /// Every app's icons, left to right.
    static func all() async -> [MenuBarIcon] {
        let own = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.processIdentifier != own && !system.contains($0.bundleIdentifier ?? "")
        }.map { (pid: $0.processIdentifier, name: displayName($0.localizedName ?? ""), bundle: $0.bundleIdentifier ?? "\($0.processIdentifier)") }
        let found = await withTaskGroup(of: [MenuBarIcon].self) { group in
            for app in apps {
                group.addTask(priority: .userInitiated) { icons(of: app.pid, name: app.name, bundle: app.bundle) }
            }
            return await group.reduce(into: [MenuBarIcon]()) { $0 += $1 }
        }
        return found.sorted { $0.frame.minX < $1.frame.minX }
    }

    /// Helpers that only hold an icon are named for the code, not for people:
    /// "PasswordsMenuBarExtra" is Passwords.
    static func displayName(_ name: String) -> String {
        for suffix in ["MenuBarExtra", "MenuBar", "MenuExtra"] where name.hasSuffix(suffix) && name.count > suffix.count {
            return String(name.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
        }
        return name
    }

    private static func icons(of pid: pid_t, name: String, bundle: String) -> [MenuBarIcon] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return [] }
        let items = WindowHandle(element: value as! AXUIElement).value(kAXChildrenAttribute, as: [AXUIElement].self) ?? []
        return items.enumerated().compactMap { index, element in
            guard let frame = WindowHandle(element: element).frame, frame.width > 1, frame.width < 500 else { return nil }
            return MenuBarIcon(id: "\(bundle)#\(index)", pid: pid, name: name, frame: frame, isTucked: false)
        }
    }
}

/// The ⌘-drag you'd do by hand, done quickly, with the pointer put back after.
enum MenuBarDrag {
    static func drag(from start: CGPoint, to end: CGPoint) async {
        await Task.detached(priority: .userInitiated) {
            let origin = CGEvent(source: nil)?.location
            let source = CGEventSource(stateID: .hidSystemState)
            let post = { (type: CGEventType, point: CGPoint) in
                let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
                event?.flags = .maskCommand
                event?.post(tap: .cghidEventTap)
            }
            post(.mouseMoved, start)
            try? await Task.sleep(for: .milliseconds(30))
            post(.leftMouseDown, start)
            try? await Task.sleep(for: .milliseconds(40))
            let steps = 14
            for step in 1...steps {
                let t = CGFloat(step) / CGFloat(steps)
                post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
                try? await Task.sleep(for: .milliseconds(12))
            }
            try? await Task.sleep(for: .milliseconds(60))
            post(.leftMouseUp, end)
            if let origin { CGWarpMouseCursorPosition(origin) }
        }.value
    }
}
