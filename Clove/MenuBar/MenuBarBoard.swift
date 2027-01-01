@preconcurrency import ApplicationServices
import AppKit
import Observation

/// An icon in the menu bar: another app's, or one of macOS's own.
struct MenuBarIcon: Identifiable, Equatable, Sendable {
    /// The app, and which of its icons this is.
    let id: String
    let pid: pid_t
    let name: String
    let frame: CGRect
    var isTucked: Bool
    /// For macOS's own, which have no app to take an icon from.
    var symbol: String?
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
            await self?.shelf?.lineUp()
            guard !Task.isCancelled else { return }
            await self?.read()
        }
    }

    func toggle(_ icon: MenuBarIcon) {
        guard moving == nil, shelf?.marks != nil else { return }
        moving = icon.id
        refused = nil
        task?.cancel()
        task = Task { [weak self] in
            guard let self else { return }
            defer { moving = nil }
            // Icons shift as others come and go, so look again right before.
            await read()
            guard let now = icons.first(where: { $0.id == icon.id }), let marks = shelf?.marks else { return }
            if now.isTucked != icon.isTucked { return }
            let target = Self.destination(for: now, line: marks.line, arrow: marks.arrow)
            await MenuBarDrag.drag(from: CGPoint(x: now.frame.midX, y: now.frame.midY), to: target)
            try? await Task.sleep(for: MenuBarHiding.settle)
            await read()
            if icons.first(where: { $0.id == icon.id })?.isTucked == icon.isTucked { refused = icon.name }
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
    /// Wi-Fi, the battery and the rest all belong to this one.
    private static let agent = "com.apple.MenuBarAgent"
    /// Signs macOS puts up itself, which aren't yours to move.
    private static let system: Set<String> = ["com.apple.controlcenter", "com.apple.accessibility.AXVisualSupportAgent"]

    /// Every app's icons, left to right.
    static func all() async -> [MenuBarIcon] {
        let own = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.processIdentifier != own && !system.contains($0.bundleIdentifier ?? "")
        }.map { (pid: $0.processIdentifier, name: displayName($0.localizedName ?? ""), bundle: $0.bundleIdentifier ?? "\($0.processIdentifier)") }
        let found = await withTaskGroup(of: [MenuBarIcon].self) { group in
            for app in apps {
                group.addTask(priority: .userInitiated) {
                    app.bundle == agent ? modules(of: app.pid) : icons(of: app.pid, name: app.name, bundle: app.bundle)
                }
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
        extras(of: pid).enumerated().compactMap { index, element in
            guard let frame = WindowHandle(element: element).frame, frame.width > 1, frame.width < 500 else { return nil }
            return MenuBarIcon(id: "\(bundle)#\(index)", pid: pid, name: name, frame: frame, isTucked: false)
        }
    }

    /// macOS's own icons. The clock and Control Center can't be moved.
    private static func modules(of pid: pid_t) -> [MenuBarIcon] {
        extras(of: pid).compactMap { element in
            let outer = WindowHandle(element: element)
            guard let frame = outer.frame, frame.width > 1, frame.width < 500 else { return nil }
            let inner = [outer] + (outer.value(kAXChildrenAttribute, as: [AXUIElement].self) ?? []).map(WindowHandle.init)
            for handle in inner {
                guard let id = handle.value(kAXIdentifierAttribute, as: String.self), let kind = moduleKind(id) else { continue }
                let name = moduleName(handle.value(kAXDescriptionAttribute, as: String.self) ?? "", kind: kind)
                return MenuBarIcon(id: id, pid: pid, name: name, frame: frame, isTucked: false, symbol: symbol(for: kind))
            }
            return nil
        }
    }

    /// "com.apple.menuextra.wifi" is "wifi". Nil for what has to stay put.
    static func moduleKind(_ identifier: String) -> String? {
        let prefix = "com.apple.menuextra."
        guard identifier.hasPrefix(prefix) else { return nil }
        let kind = identifier.dropFirst(prefix.count).lowercased()
        return ["clock", "controlcenter"].contains(kind) ? nil : kind
    }

    /// "Wi-Fi, connected, 3 bars" is Wi-Fi.
    static func moduleName(_ description: String, kind: String) -> String {
        let name = description.prefix { $0 != "," }.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? kind.capitalized : name
    }

    private static func symbol(for kind: String) -> String {
        let symbols = [
            "wifi": "wifi", "battery": "battery.75percent", "sound": "speaker.wave.2.fill", "audiovideo": "video.fill",
            "bluetooth": "headphones", "focus": "moon.fill", "display": "sun.max.fill", "screenmirroring": "rectangle.on.rectangle",
            "nowplaying": "play.circle.fill", "airdrop": "dot.radiowaves.left.and.right", "user": "person.crop.circle",
            "keyboard": "keyboard", "textinput": "character.textbox", "spotlight": "magnifyingglass", "siri": "waveform",
            "timemachine": "clock.arrow.circlepath", "vpn": "network.badge.shield.half.filled", "weather": "cloud.sun.fill", "timer": "timer",
        ]
        return symbols.first { kind.contains($0.key) }?.value ?? "switch.2"
    }

    private static func extras(of pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, "AXExtrasMenuBar" as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return [] }
        return WindowHandle(element: value as! AXUIElement).value(kAXChildrenAttribute, as: [AXUIElement].self) ?? []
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
