@preconcurrency import ApplicationServices
import AppKit

/// Accessibility's handle on a window. Calls go to the app that owns it, so
/// they're made off the main thread, and a stuck app gives up quickly.
struct WindowHandle: @unchecked Sendable {
    let element: AXUIElement

    func value<T>(_ name: String, as type: T.Type = T.self) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    func set(_ name: String, _ value: CFTypeRef) {
        AXUIElementSetAttributeValue(element, name as CFString, value)
    }

    var frame: CGRect? {
        var position: CFTypeRef?, size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position, CFGetTypeID(position) == AXValueGetTypeID(),
              let size, CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin)
        AXValueGetValue(size as! AXValue, .cgSize, &rect.size)
        return rect
    }

    func setOrigin(_ origin: CGPoint) {
        var origin = origin
        if let value = AXValueCreate(.cgPoint, &origin) { set(kAXPositionAttribute, value) }
    }

    func setSize(_ size: CGSize) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) { set(kAXSizeAttribute, value) }
    }

    func raise() {
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
    }
}

/// A window you could snap: any app's, on screen or minimized.
struct DesktopWindow: Identifiable, Sendable {
    let id: CGWindowID
    let pid: pid_t
    let handle: WindowHandle
    let title: String
    let frame: CGRect
    let isMinimized: Bool
    let isFullScreen: Bool
    /// 0 is the frontmost. Minimized windows come last.
    var stackOrder = Int.max
}

/// The window server's number for an Accessibility window. There's no public
/// way from one to the other, and matching by position mixes up stacked windows.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

enum DesktopWindows {
    /// Every ordinary window, front to back, then the minimized ones. Apps are
    /// asked side by side, so one slow app doesn't hold up the rest.
    static func all() async -> [DesktopWindow] {
        let order = onScreen()
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden }.map(\.processIdentifier)
        let found = await withTaskGroup(of: [DesktopWindow].self) { group in
            for pid in apps {
                group.addTask(priority: .userInitiated) { windows(of: pid) }
            }
            return await group.reduce(into: [DesktopWindow]()) { $0 += $1 }
        }
        let rank = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let visible = found.filter { !$0.isMinimized && rank[$0.id] != nil }.sorted { rank[$0.id, default: 0] < rank[$1.id, default: 0] }
        return (visible + found.filter(\.isMinimized).sorted { $0.id < $1.id }).enumerated().map { index, window in
            var window = window
            window.stackOrder = index
            return window
        }
    }

    /// Window numbers on this space, front to back. Needs no permission.
    static func onScreen() -> [CGWindowID] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0 else { return nil }
            return info[kCGWindowNumber as String] as? CGWindowID
        }
    }

    private static func windows(of pid: pid_t) -> [DesktopWindow] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        let elements = WindowHandle(element: app).value(kAXWindowsAttribute, as: [AXUIElement].self) ?? []
        return elements.compactMap { element in
            AXUIElementSetMessagingTimeout(element, 0.2)
            let handle = WindowHandle(element: element)
            guard handle.value(kAXSubroleAttribute, as: String.self) == kAXStandardWindowSubrole,
                  let frame = handle.frame, frame.width > 120, frame.height > 80 else { return nil }
            var id: CGWindowID = 0
            guard _AXUIElementGetWindow(element, &id) == .success, id != 0 else { return nil }
            return DesktopWindow(
                id: id, pid: pid, handle: handle,
                title: handle.value(kAXTitleAttribute, as: String.self) ?? "",
                frame: frame,
                isMinimized: handle.value(kAXMinimizedAttribute, as: Bool.self) ?? false,
                isFullScreen: handle.value("AXFullScreen", as: Bool.self) ?? false
            )
        }
    }
}
