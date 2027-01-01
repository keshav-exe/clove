import AppKit
import SwiftUI

/// Snapping from the keyboard. Tap the shortcut and the next window slides
/// into the space beside the one you're in. Hold it to choose: tap again for
/// the window after, arrows for the side, and let go to drop it in place.
///
/// Nothing runs between presses. It needs the Accessibility permission, the
/// only way one app can move another's windows.
@MainActor
final class WindowSnapper {
    /// Keys that only belong to Clove while the shortcut is held down.
    var onHolding: (Bool) -> Void = { _ in }
    var modifiers: () -> KeyModifiers = { [] }

    private(set) var canPutBack = false

    private var session: SnapSession?
    private var loading: Task<Void, Never>?
    private var moving: Task<Void, Never>?
    private var holdTimer: Timer?
    private var showTask: Task<Void, Never>?
    /// Taps and letting go, while the windows were still being looked up.
    private var pendingSteps = 0
    private var pendingCommit = false
    private var pendingAll = false

    private var rotation = SnapRotation()
    private var history: [[WindowMover.Move]] = []
    /// The smallest size each window has agreed to, for those that refused one.
    private var floors: [CGWindowID: CGSize] = [:]
    private let stage = SnapStage()

    /// A tap shorter than this snaps without showing anything to choose from.
    static let holdDelay = Duration.milliseconds(140)

    // MARK: - From the keyboard

    func press() {
        if session != nil {
            session?.move(by: 1)
            showNow()
            return
        }
        if loading != nil {
            pendingSteps += 1
            return
        }
        begin(holding: true)
    }

    func step(by amount: Int) {
        session?.move(by: amount)
        showNow()
    }

    func put(on side: SnapLayout.Side) {
        session?.put(on: side)
        showNow()
    }

    func cancel() {
        loading?.cancel()
        loading = nil
        session = nil
        endHold()
        stage.hide()
    }

    // MARK: - From the search bar

    func snapNext() {
        begin(holding: false)
    }

    func arrangeAll() {
        pendingAll = true
        begin(holding: false)
    }

    /// Everything from the last snap goes back where it was.
    func putBack() {
        cancel()
        guard let moves = history.popLast() else { return }
        canPutBack = !history.isEmpty
        moving = Task { await WindowMover.move(moves, animated: animates) }
    }

    // MARK: - Choosing

    private func begin(holding: Bool) {
        guard AccessibilityAccess.isGranted else {
            pendingAll = false
            PermissionGuide.shared.show(.accessibility)
            return
        }
        pendingSteps = 0
        pendingCommit = !holding
        if holding { startHold() }
        loading = Task { [weak self] in
            async let hidden = DesktopWindows.outOfView()
            var windows = await DesktopWindows.inView()
            // Two in view is enough to begin. The minimized ones can catch up.
            let canStart = windows.count > 1
            if !canStart { windows += await hidden }
            guard let self, !Task.isCancelled else { return }
            loading = nil
            start(with: windows)
            guard canStart, let session else { return }
            let late = await hidden
            if self.session === session { session.add(late) }
        }
        if holding { stage.prepare() }
    }

    private func start(with windows: [DesktopWindow]) {
        let all = pendingAll
        pendingAll = false
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let visible = windows.filter { !$0.isMinimized }
        guard let anchor = visible.first(where: { $0.pid == front }) ?? visible.first,
              !anchor.isFullScreen, windows.count > 1, let screen = Self.screen(of: anchor.frame) else {
            cancel()
            NSSound.beep()
            return
        }
        let others = windows.filter { $0.id != anchor.id && !$0.isFullScreen }
        let order = rotation.order(others.map(\.id), anchor: anchor.id)
        let byID = Dictionary(others.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let session = SnapSession(anchor: anchor, candidates: order.compactMap { byID[$0] }, area: Self.area(of: screen), gap: Self.gap, floors: floors)
        if pendingSteps > 0 { session.move(by: pendingSteps) }
        self.session = session
        if all {
            session.pickAll()
            commit()
        } else if pendingCommit {
            commit()
        } else if showTask == nil {
            showNow()
        }
    }

    /// Watches for the shortcut's modifiers coming up. Only while they're down.
    private func startHold() {
        onHolding(true)
        showTask = Task { [weak self] in
            try? await Task.sleep(for: Self.holdDelay)
            guard let self, !Task.isCancelled else { return }
            showTask = nil
            if session != nil { showNow() }
        }
        holdTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHold() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func checkHold() {
        let held = KeyModifiers(cocoa: NSEvent.modifierFlags)
        guard !held.isSuperset(of: modifiers()) else { return }
        endHold()
        if session != nil { commit() } else { pendingCommit = true }
    }

    private func endHold() {
        showTask?.cancel()
        showTask = nil
        holdTimer?.invalidate()
        holdTimer = nil
        onHolding(false)
    }

    private func showNow() {
        guard let session else { return }
        showTask?.cancel()
        showTask = nil
        stage.show(session, canPutBack: canPutBack)
    }

    // MARK: - Moving

    private func commit() {
        guard let session else { return }
        self.session = nil
        endHold()
        stage.hide()
        let moves = session.moves
        guard !moves.isEmpty else { return }
        let picked = session.picksAll ? nil : session.picked
        if let picked { rotation.use(picked.id) }
        history.append(moves.map { .init(window: $0.window, frame: $0.window.frame) })
        if history.count > 10 { history.removeFirst() }
        canPutBack = true

        let animated = animates
        moving = Task {
            // Both at once: waiting for one to finish is what makes a snap feel late.
            async let raised: Void = Self.bringForward(picked, behind: session.anchor)
            let landed = await WindowMover.move(moves, animated: animated)
            await raised
            guard let picked, let size = landed[picked.id]?.size else { return }
            let asked = session.pair.partner.size
            if size.width > asked.width + 1 || size.height > asked.height + 1 { floors[picked.id] = size }
            guard let roomier = SnapLayout.makingRoom(session.pair, partnerSize: size, area: session.area, gap: session.gap) else { return }
            await WindowMover.move([.init(window: session.anchor, frame: roomier.anchor), .init(window: picked, frame: roomier.partner)], animated: animated)
        }
    }

    /// The joining window comes up from behind the others, and the keyboard
    /// stays with the window you were in.
    private static func bringForward(_ window: DesktopWindow?, behind anchor: DesktopWindow) async {
        guard let window else { return }
        await Task.detached(priority: .userInitiated) {
            window.handle.raise()
            if window.pid == anchor.pid {
                anchor.handle.raise()
                return
            }
            // An app in the background can't always put a window over the
            // active app's others. Then it's made active for a moment.
            try? await Task.sleep(for: .milliseconds(30))
            let order = DesktopWindows.onScreen()
            let place = order.firstIndex(of: window.id) ?? .max
            guard place > 1 else { return }
            let front = WindowHandle(element: AXUIElementCreateApplication(window.pid))
            front.set(kAXFrontmostAttribute, kCFBooleanTrue)
            window.handle.raise()
            try? await Task.sleep(for: .milliseconds(30))
            WindowHandle(element: AXUIElementCreateApplication(anchor.pid)).set(kAXFrontmostAttribute, kCFBooleanTrue)
            anchor.handle.raise()
        }.value
    }

    private var animates: Bool { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: - Screens

    private static var flip: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    private static func screen(of frame: CGRect) -> NSScreen? {
        let cocoa = CGRect(x: frame.minX, y: flip - frame.maxY, width: frame.width, height: frame.height)
        let overlap = { (screen: NSScreen) in
            let shared = screen.frame.intersection(cocoa)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return NSScreen.screens.max { overlap($0) < overlap($1) }
    }

    private static func area(of screen: NSScreen) -> CGRect {
        let visible = screen.visibleFrame
        return CGRect(x: visible.minX, y: flip - visible.maxY, width: visible.width, height: visible.height)
    }

    /// The same margins macOS leaves around tiled windows, if you have them on.
    private static var gap: CGFloat {
        let on = UserDefaults(suiteName: "com.apple.WindowManager")?.object(forKey: "EnableTiledWindowMargins") as? Bool ?? true
        return on ? 8 : 0
    }
}
