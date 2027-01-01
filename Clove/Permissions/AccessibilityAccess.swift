import ApplicationServices

enum AccessibilityAccess {
    static var isGranted: Bool {
        AXIsProcessTrusted()
    }

    /// Asks for something that needs the permission, and is turned down. That's
    /// what puts Clove under Recently Requested, behind the list's + button.
    static func leaveRequest() {
        let app = AXUIElementCreateSystemWide()
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXFocusedApplicationAttribute as CFString, &value)
    }
}
