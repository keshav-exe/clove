import AppKit
import SwiftUI

/// Snapping from the keyboard. Tap the shortcut and the next window slides
/// into the space beside the one you're in. Hold it to choose: which window,
/// what layout, how big, which side. Let go to drop it all in place.
///
/// Nothing runs between presses. It needs the Accessibility permission, the
/// only way one app can move another's windows.
@MainActor
final class WindowSnapper {
    /// Keys that only belong to Clove while the shortcut is held down.
    var onHolding: (Bool) -> Void = { _ in }
    var modifiers: () -> KeyModifiers = { [] }

    private(set) var canPutBack = false
    /// Keeps what was snapped together fitted together.
    let links = SnapLinks()

    private var session: SnapSession?
    private var loading: Task<Void, Never>?
    private var restoring: Task<Void, Never>?
    private var holdTimer: Timer?
    private var showTask: Task<Void, Never>?
    /// Keys pressed, and letting go, while the windows were still being looked up.
    private var pending: [(SnapSession) -> Void] = []
    private var pendingCommit = false

    private var rotation = SnapRotation()
    private var history: [[WindowMover.Move]] = []
    /// What's been learned about the sizes windows agree to.
    private var limits: [CGWindowID: SnapLayout.Limits] = [:]
    private let stage = SnapStage()

    /// A tap shorter than this snaps without showing anything to choose from.
    static let holdDelay = Duration.milliseconds(140)

    // MARK: - From the keyboard

    func press() {
        if session != nil || loading != nil {
            choose { $0.move(by: 1) }
        } else {
            begin(holding: true)
        }
    }

    /// Any other key while the shortcut's held.
    func choose(_ change: @escaping (SnapSession) -> Void) {
        if let session {
            change(session)
            showNow()
        } else if loading != nil {
            pending.append(change)
        }
    }

    func cancel() {
        loading?.cancel()
        loading = nil
        session = nil
        pending = []
        endHold()
        stage.hide()
    }

    // MARK: - From the search bar

    func snapNext() {
        begin(holding: false)
    }

    /// Beeps when there aren't enough windows for it.
    func arrange(_ arrangement: SnapArrangement) {
        begin(holding: false) { $0.use(arrangement) } allow: { $0.arrangement == arrangement }
    }

    /// Whichever layout fits the number of windows out.
    func arrangeAll() {
        begin(holding: false) { session in
            session.use([.everything, .grid, .stack, .pair].first(where: session.offered.contains) ?? .single)
        }
    }

    func put(_ spot: SnapSpot) {
        begin(holding: false) { $0.use(spot) }
    }

    /// Beeps with only one screen.
    func sendToNextScreen() {
        begin(holding: false) { session in
            session.use(.fill)
            session.nextScreen()
        } allow: { $0.areas.count > 1 }
    }

    /// Everything from the last snap goes back where it was.
    func putBack() {
        cancel()
        restoring?.cancel()
        guard let moves = history.popLast() else { return }
        canPutBack = !history.isEmpty
        links.unlink(moves.map(\.window.id))
        let animated = animates
        Task { await WindowMover.move(moves, animated: animated) }
    }

    // MARK: - Choosing

    private func begin(holding: Bool, setup: @escaping (SnapSession) -> Void = { _ in }, allow: @escaping (SnapSession) -> Bool = { _ in true }) {
        guard AccessibilityAccess.isGranted else {
            PermissionGuide.shared.show(.accessibility)
            return
        }
        loading?.cancel()
        pending = [setup]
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
            start(with: windows, allow: allow)
            guard canStart, let session else { return }
            let late = await hidden
            if self.session === session { session.add(late) }
        }
        if holding { stage.prepare() }
    }

    private func start(with windows: [DesktopWindow], allow: (SnapSession) -> Bool) {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let visible = windows.filter { !$0.isMinimized }
        guard let anchor = visible.first(where: { $0.pid == front }) ?? visible.first,
              !anchor.isFullScreen, let screen = Self.screen(of: anchor.frame) else { return refuse() }
        // A window that's been seen at a size it once refused can be that size after all.
        for window in windows { limits[window.id] = limits[window.id]?.allowing(window.frame.size) }

        let others = windows.filter { $0.id != anchor.id && !$0.isFullScreen }
        let order = rotation.order(others.map(\.id), anchor: anchor.id)
        let byID = Dictionary(others.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let areas = [screen] + NSScreen.screens.filter { $0 != screen }
        let session = SnapSession(
            anchor: anchor, candidates: order.compactMap { byID[$0] }, areas: areas.map(Self.area), gap: Self.gap, limits: limits
        )
        pending.forEach { $0(session) }
        // The setup is always there; anything after it is a key that was pressed.
        let hasChosen = pending.count > 1
        pending = []
        guard allow(session) else { return refuse() }
        self.session = session
        if pendingCommit {
            commit()
        } else if showTask == nil || hasChosen {
            showNow()
        }
    }

    private func refuse() {
        cancel()
        NSSound.beep()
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
        if session.arrangement == .pair, let picked = session.picked { rotation.use(picked.id) }
        remember(moves)
        links.unlink(moves.map(\.window.id))

        let animated = animates
        Task {
            // Both at once: waiting for one to finish is what makes a snap feel late.
            async let raised: Void = Self.bringForward(moves.dropFirst().map(\.window), behind: session.anchor)
            var landed = await WindowMover.move(moves, animated: animated)
            await raised
            // Someone wouldn't take their size: everyone else makes up for it.
            let fixes = session.settle(landed)
            if !fixes.isEmpty { landed.merge(await WindowMover.move(fixes, animated: animated)) { $1 } }
            for move in moves { limits[move.window.id] = session.limits[move.window.id] }
            if moves.count > 1, links.isOn() {
                links.link(moves.map(\.window), frames: landed, gap: session.gap, limits: session.limits)
            }
        }
    }

    private func remember(_ moves: [WindowMover.Move]) {
        history.append(moves.map { .init(window: $0.window, frame: $0.window.frame) })
        if history.count > 10 { history.removeFirst() }
        canPutBack = true
    }

    /// The joining windows come up from behind the others, and the keyboard
    /// stays with the window you were in.
    private static func bringForward(_ windows: [DesktopWindow], behind anchor: DesktopWindow) async {
        guard !windows.isEmpty else { return }
        await Task.detached(priority: .userInitiated) {
            // Back to front, so the first ends up nearest yours.
            for window in windows.reversed() { window.handle.raise() }
            if windows.contains(where: { $0.pid == anchor.pid }) { anchor.handle.raise() }
            guard windows.contains(where: { $0.pid != anchor.pid }) else { return }
            // An app in the background can't always put a window over the
            // active app's others. Then it's made active for a moment.
            try? await Task.sleep(for: .milliseconds(30))
            let front = Set(DesktopWindows.onScreen().prefix(windows.count + 1))
            let buried = windows.filter { $0.pid != anchor.pid && !front.contains($0.id) }
            guard !buried.isEmpty else { return }
            for window in buried.reversed() {
                WindowHandle(element: AXUIElementCreateApplication(window.pid)).set(kAXFrontmostAttribute, kCFBooleanTrue)
                window.handle.raise()
            }
            try? await Task.sleep(for: .milliseconds(30))
            WindowHandle(element: AXUIElementCreateApplication(anchor.pid)).set(kAXFrontmostAttribute, kCFBooleanTrue)
            anchor.handle.raise()
        }.value
    }

    // MARK: - Saved arrangements

    /// The windows you can see right now, and where they are. Clove's own stay out of it.
    func capture() async -> SavedArrangement? {
        guard AccessibilityAccess.isGranted else {
            PermissionGuide.shared.show(.accessibility)
            return nil
        }
        let windows = SavedArrangement.visible(await DesktopWindows.inView().filter { $0.pid != getpid() })
        let screens = NSScreen.screens
        let saved = windows.compactMap { window -> SavedArrangement.Window? in
            guard let app = NSRunningApplication(processIdentifier: window.pid), let bundleID = app.bundleIdentifier,
                  let screen = Self.screen(of: window.frame) else { return nil }
            return .init(
                app: bundleID, appName: app.localizedName ?? bundleID, title: window.title,
                frame: SavedArrangement.fraction(window.frame, of: Self.area(of: screen)), screen: screens.firstIndex(of: screen) ?? 0
            )
        }
        guard !saved.isEmpty else {
            NSSound.beep()
            return nil
        }
        var arrangement = SavedArrangement(name: "", windows: saved)
        arrangement.name = SavedArrangement.name(for: arrangement.apps)
        return arrangement
    }

    /// Brings an arrangement back. Open windows go at once; apps that aren't
    /// open are opened, and their windows placed as they turn up.
    func restore(_ arrangement: SavedArrangement) {
        guard AccessibilityAccess.isGranted else { return PermissionGuide.shared.show(.accessibility) }
        cancel()
        restoring?.cancel()
        restoring = Task {
            async let hidden = DesktopWindows.outOfView()
            let open = await (DesktopWindows.inView() + hidden).filter { !$0.isFullScreen }
            guard !Task.isCancelled else { return }
            let places = arrangement.windows
            let matches = SavedArrangement.match(places, with: open.map { (Self.bundleID(of: $0.pid), $0.title) })
            var used = Set(matches.values.map { open[$0].id })
            let ready = places.indices.compactMap { place in matches[place].map { self.move(open[$0], to: places[place]) } }
            if !ready.isEmpty {
                remember(ready)
                links.unlink(ready.map(\.window.id))
                async let raised: Void = Self.bringForward(ready.dropFirst().map(\.window), behind: ready[0].window)
                let landed = await WindowMover.move(ready, animated: animates)
                await raised
                if ready.count > 1, links.isOn() {
                    links.link(ready.map(\.window), frames: landed, gap: Self.gap, limits: limits)
                }
            }

            var missing = places.indices.filter { matches[$0] == nil }.map { places[$0] }
            // An app that's open but short of a window gets no second one: only it can make those.
            let present = Set(matches.keys.map { places[$0].app })
            missing.removeAll { present.contains($0.app) }
            guard !missing.isEmpty, !Task.isCancelled else { return }
            for app in Set(missing.map(\.app)) {
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else {
                    missing.removeAll { $0.app == app }
                    continue
                }
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            }
            // Big apps take their time. Nobody's kept waiting past this.
            let deadline = ContinuousClock.now + .seconds(15)
            while !missing.isEmpty, ContinuousClock.now < deadline, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                for app in Set(missing.map(\.app)) {
                    for running in NSRunningApplication.runningApplications(withBundleIdentifier: app) {
                        let pid = running.processIdentifier
                        let windows = await Task.detached { DesktopWindows.windows(of: pid) }.value
                        for window in windows where !used.contains(window.id) {
                            guard let index = missing.firstIndex(where: { $0.app == app }), !Task.isCancelled else { break }
                            used.insert(window.id)
                            let move = move(window, to: missing.remove(at: index))
                            let animated = animates
                            Task { await WindowMover.move([move], animated: animated) }
                        }
                    }
                }
            }
        }
    }

    private func move(_ window: DesktopWindow, to place: SavedArrangement.Window) -> WindowMover.Move {
        let screens = NSScreen.screens
        let area = Self.area(of: screens.indices.contains(place.screen) ? screens[place.screen] : screens[0])
        return .init(window: window, frame: SavedArrangement.frame(place.frame, in: area))
    }

    private static func bundleID(of pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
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
