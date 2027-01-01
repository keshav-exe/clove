@preconcurrency import ApplicationServices
import AppKit

/// Accessibility's handle on a window. Calls go to the app that owns it, so
/// they're made off the main thread, and a stuck app gives up quickly.
///
/// Clove's own windows are the exception: macOS answers for them on the thread
/// that asks, and a window touched off the main thread takes the app down.
/// Those calls always hop to the main thread.
struct WindowHandle: @unchecked Sendable {
    let element: AXUIElement
    private let isOurs: Bool

    init(element: AXUIElement) {
        self.element = element
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        isOurs = pid == getpid()
    }

    private func ask<T>(_ work: () -> T) -> T {
        isOurs && !Thread.isMainThread ? DispatchQueue.main.sync(execute: work) : work()
    }

    func value<T>(_ name: String, as type: T.Type = T.self) -> T? {
        values([name]).first.flatMap { $0 as? T }
    }

    /// Several answers for the price of one question. What the app doesn't
    /// answer comes back as something no cast will take.
    func values(_ names: [String]) -> [AnyObject] {
        ask {
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, [], &values) == .success,
                  let values = values as? [AnyObject], values.count == names.count else { return [] }
            return values
        }
    }

    func set(_ name: String, _ value: CFTypeRef) {
        _ = ask { AXUIElementSetAttributeValue(element, name as CFString, value) }
    }

    /// The window server's number for it.
    var windowID: CGWindowID? {
        var id: CGWindowID = 0
        return ask { _AXUIElementGetWindow(element, &id) } == .success && id != 0 ? id : nil
    }

    var frame: CGRect? {
        let values = values([kAXPositionAttribute, kAXSizeAttribute])
        return values.count == 2 ? Self.frame(position: values[0], size: values[1]) : nil
    }

    static func frame(position: AnyObject, size: AnyObject) -> CGRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &rect.origin),
              AXValueGetValue(size as! AXValue, .cgSize, &rect.size) else { return nil }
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
        _ = ask { AXUIElementPerformAction(element, kAXRaiseAction as CFString) }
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
    /// Apps with a window in view.
    static func inView() async -> [DesktopWindow] {
        let sight = sight()
        return await windows(of: apps().filter(sight.owners.contains), order: sight.order)
    }

    /// The other apps, which can only have minimized windows to offer. Asked
    /// separately, so nobody waits for apps that aren't even on screen.
    static func outOfView() async -> [DesktopWindow] {
        let sight = sight()
        return await windows(of: apps().filter { !sight.owners.contains($0) }, order: sight.order)
    }

    /// Window numbers on this space, front to back. Needs no permission.
    static func onScreen() -> [CGWindowID] { sight().order }

    private static func sight() -> (order: [CGWindowID], owners: Set<pid_t>) {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = list.filter { $0[kCGWindowLayer as String] as? Int == 0 }
        return (
            windows.compactMap { $0[kCGWindowNumber as String] as? CGWindowID },
            Set(windows.compactMap { $0[kCGWindowOwnerPID as String] as? pid_t })
        )
    }

    private static func apps() -> [pid_t] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden }.map(\.processIdentifier)
    }

    /// Every ordinary window, front to back, then the minimized ones. Apps are
    /// asked side by side, so one slow app doesn't hold up the rest.
    private static func windows(of apps: [pid_t], order: [CGWindowID]) async -> [DesktopWindow] {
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

    static func windows(of pid: pid_t) -> [DesktopWindow] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2)
        let elements = WindowHandle(element: app).value(kAXWindowsAttribute, as: [AXUIElement].self) ?? []
        return elements.compactMap { element in
            AXUIElementSetMessagingTimeout(element, 0.2)
            let handle = WindowHandle(element: element)
            let values = handle.values([
                kAXSubroleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXTitleAttribute, kAXMinimizedAttribute, "AXFullScreen",
            ])
            guard values.count == 6, values[0] as? String == kAXStandardWindowSubrole,
                  let frame = WindowHandle.frame(position: values[1], size: values[2]), frame.width > 120, frame.height > 80,
                  let id = handle.windowID else { return nil }
            return DesktopWindow(
                id: id, pid: pid, handle: handle,
                title: values[3] as? String ?? "",
                frame: frame,
                isMinimized: values[4] as? Bool ?? false,
                isFullScreen: values[5] as? Bool ?? false
            )
        }
    }
}
