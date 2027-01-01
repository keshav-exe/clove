import AppKit
import SwiftUI

/// Walks you through a permission: everything dims but System Settings, and a
/// card beside it holds Clove's icon and says what to do with it. It leaves on
/// its own once the permission is on.
///
/// Nothing is read from System Settings but where its window is, which takes
/// no permission.
@MainActor
final class PermissionGuide {
    static let shared = PermissionGuide()

    @MainActor
    @Observable
    final class Model {
        enum Phase { case ready, dragging, dropped, done }

        var permission = MacPermission.accessibility
        var phase = Phase.ready
        var isShown = false
    }

    private nonisolated static let settingsID = "com.apple.systempreferences"
    private static let dim = 0.55

    private let model = Model()
    private var shades: [NSPanel] = []
    private var card: NSPanel?
    private var timer: Timer?
    private var activation: NSObjectProtocol?
    private var closing: Task<Void, Never>?
    /// The app you were in, to hand you back to when it's done.
    private var origin: NSRunningApplication?

    private var settingsWindow: CGWindowID?
    private var settingsFrame: CGRect?
    private var settledAt: CFTimeInterval = 0
    private var startedAt: CFTimeInterval = 0
    private var ticks = 0

    func show(_ permission: MacPermission) {
        guard !permission.isGranted else { return }
        if timer == nil { origin = NSWorkspace.shared.frontmostApplication }
        tearDown()
        model.permission = permission
        model.phase = .ready
        startedAt = CACurrentMediaTime()

        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        for screen in NSScreen.screens { shades.append(makeShade(on: screen)) }
        fadeShades(to: Self.dim, over: 0.28)

        let card = makeCard()
        if let area = screen?.visibleFrame {
            card.setFrameOrigin(CGPoint(x: area.midX - card.frame.width / 2, y: area.midY - card.frame.height / 2))
        }
        card.orderFrontRegardless()
        self.card = card
        // On the next turn, so it grows in from its starting size.
        DispatchQueue.main.async { [model] in model.isShown = true }

        if permission == .accessibility { AccessibilityAccess.leaveRequest() }
        NSWorkspace.shared.open(permission.settingsURL)
        watch()
    }

    func dismiss() {
        guard timer != nil else { return }
        stopWatching()
        model.isShown = false
        fadeShades(to: 0, over: 0.2)
        closing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled else { return }
            self?.tearDown()
        }
    }

    private func finish() {
        model.phase = .done
        stopWatching()
        // Long enough to see the tick, then back to what you were doing.
        closing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1100))
            guard let self, !Task.isCancelled else { return }
            model.isShown = false
            fadeShades(to: 0, over: 0.25)
            origin?.activate()
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            tearDown()
        }
    }

    private func tearDown() {
        closing?.cancel()
        closing = nil
        stopWatching()
        model.isShown = false
        shades.forEach { $0.orderOut(nil) }
        shades = []
        card?.orderOut(nil)
        card = nil
        settingsWindow = nil
        settingsFrame = nil
        ticks = 0
    }

    // MARK: - Keeping up with System Settings

    /// Only while the guide is up.
    private func watch() {
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Going to another app means you've moved on. Password and Touch ID
        // prompts aren't ordinary apps, so they don't count.
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let app, app.activationPolicy == .regular, app.bundleIdentifier != Self.settingsID, app.processIdentifier != getpid() else { return }
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    private func stopWatching() {
        timer?.invalidate()
        timer = nil
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        activation = nil
    }

    private func tick() {
        ticks += 1
        if ticks % 20 == 0, model.permission.isGranted { return finish() }

        if let settingsWindow {
            guard let frame = Self.frame(of: settingsWindow) else {
                // Closed or minimized: there's nothing left to guide you through.
                return dismiss()
            }
            if frame != settingsFrame { follow(frame) }
            if ticks % 15 == 0 { keepSettingsBright(settingsWindow) }
        } else if ticks % 6 == 0 {
            settingsWindow = Self.findSettings()
            if settingsWindow == nil, CACurrentMediaTime() - startedAt > 15 { dismiss() }
        }
    }

    /// The first time the card glides over from the middle of the screen; after
    /// that it's stuck to the window, however it's dragged around.
    private func follow(_ frame: CGRect) {
        guard let card else { return }
        let isFirst = settingsFrame == nil
        let now = CACurrentMediaTime()
        guard isFirst || now >= settledAt else { return }
        settingsFrame = frame
        let place = Self.place(beside: frame)
        guard isFirst, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            card.setFrameOrigin(place)
            return
        }
        settledAt = now + 0.42
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.4
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            card.animator().setFrame(CGRect(origin: place, size: card.frame.size), display: true)
        }
    }

    /// Under the list if there's room, or else beside the window. Failing both
    /// it sits over the bottom right corner, clear of the + button at the left.
    static func place(for size: CGSize, beside frame: CGRect, in area: CGRect) -> CGPoint {
        let gap: CGFloat = 14, edge: CGFloat = 8
        let sidebar = min(230, frame.width / 3)
        let under = frame.minX + sidebar + (frame.width - sidebar - size.width) / 2
        let bottom = frame.minY
        let spot = if frame.minY - gap - size.height >= area.minY + edge {
            CGPoint(x: under, y: frame.minY - gap - size.height)
        } else if frame.maxX + gap + size.width <= area.maxX - edge {
            CGPoint(x: frame.maxX + gap, y: bottom)
        } else if frame.minX - gap - size.width >= area.minX + edge {
            CGPoint(x: frame.minX - gap - size.width, y: bottom)
        } else {
            CGPoint(x: frame.maxX - size.width - edge, y: bottom + edge)
        }
        return CGPoint(
            x: min(max(spot.x, area.minX + edge), area.maxX - size.width - edge).rounded(),
            y: min(max(spot.y, area.minY + edge), area.maxY - size.height - edge).rounded()
        )
    }

    /// Where the card's window goes, which is bigger than the card by its shadow.
    private static func place(beside frame: CGRect) -> CGPoint {
        let screen = NSScreen.screens.max { $0.frame.intersection(frame).area < $1.frame.intersection(frame).area }
        let spot = place(for: PermissionCard.size, beside: frame, in: screen?.visibleFrame ?? frame)
        return CGPoint(x: spot.x - PermissionCard.margin, y: spot.y - PermissionCard.margin)
    }

    /// The shade belongs right behind System Settings, whatever a click did.
    private func keepSettingsBright(_ settings: CGWindowID) {
        let order = DesktopWindows.onScreen()
        guard let place = order.firstIndex(of: settings) else { return }
        for shade in shades {
            if let other = order.firstIndex(of: CGWindowID(shade.windowNumber)), other < place {
                shade.order(.below, relativeTo: Int(settings))
            }
        }
    }

    private static func findSettings() -> CGWindowID? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: settingsID).first?.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return list.first { info in
            info[kCGWindowOwnerPID as String] as? pid_t == pid && info[kCGWindowLayer as String] as? Int == 0
                && (bounds(info)?.height ?? 0) > 200
        }?[kCGWindowNumber as String] as? CGWindowID
    }

    private static func frame(of window: CGWindowID) -> CGRect? {
        guard let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[String: Any]])?.first,
              info[kCGWindowIsOnscreen as String] as? Bool == true, let bounds = bounds(info) else { return nil }
        let flip = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: bounds.minX, y: flip - bounds.maxY, width: bounds.width, height: bounds.height)
    }

    private static func bounds(_ info: [String: Any]) -> CGRect? {
        (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    // MARK: - Windows

    private func fadeShades(to alpha: Double, over duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            shades.forEach { $0.animator().alphaValue = alpha }
        }
    }

    /// An ordinary window, so the active app, System Settings, stands in front of it.
    private func makeShade(on screen: NSScreen) -> NSPanel {
        let shade = Self.makePanel(size: screen.frame.size)
        shade.level = .normal
        shade.backgroundColor = .black
        shade.alphaValue = 0
        let view = ShadeView()
        view.onClick = { [weak self] in self?.dismiss() }
        shade.contentView = view
        shade.setFrame(screen.frame, display: false)
        shade.orderFrontRegardless()
        return shade
    }

    private func makeCard() -> NSPanel {
        let host = NSHostingView(rootView: PermissionCard(model: model) { [weak self] in self?.dismiss() })
        host.safeAreaRegions = []
        host.sizingOptions = []
        let card = Self.makePanel(size: PermissionCard.canvas)
        card.level = .floating
        card.appearance = NSAppearance(named: .darkAqua)
        card.contentView = host
        return card
    }

    private static func makePanel(size: CGSize) -> NSPanel {
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        return panel
    }
}

/// A click on the dark part puts the guide away, without first pulling the
/// shade over System Settings.
private final class ShadeView: NSView {
    var onClick: () -> Void = {}

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        NSApp.preventWindowOrdering()
        onClick()
    }
}

private extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
