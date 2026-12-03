import AppKit
import SwiftUI

/// Runs the island: puts its window over the notch, decides when it opens and
/// closes, and lets every click outside it fall through to the menu bar.
///
/// One island, opened two ways:
/// - Hover the notch: it opens without taking focus, and closes again as
///   soon as the pointer leaves. Passing by never steals your typing.
/// - Click it, or press the shortcut: it opens focused, and stays until you
///   press Esc, click the notch or anywhere else, or press the shortcut again.
///   Clicking into a hovered island focuses it the same way.
@MainActor
final class NotchController {
    let notch: NotchModel
    /// Called instead of opening while Clove is locked, to show activation.
    var onLocked: () -> Void = {}
    private let menu: CloveMenu

    private let model: AppModel
    private let window = NotchWindow()
    private var keyRouter: PanelKeyRouter?
    private var monitors: [Any] = []
    private var screenObserver: (any NSObjectProtocol)?
    private var activeObservers: [any NSObjectProtocol] = []
    private var activeTimer: Timer?

    private var hoverTask: Task<Void, Never>?
    /// While the island is open just to look, checks now and then that the
    /// pointer is still near it. Pointer moves alone can't be trusted to
    /// close it: none arrive while you type, or while secure input is on.
    private var peekWatch: Timer?
    /// Something opened the island on purpose for a while (Shotput arriving):
    /// the watch leaves it be until then.
    private var holdOpenUntil = Date.distantPast
    private var collapseTask: Task<Void, Never>?
    private var unloadTask: Task<Void, Never>?


    private var isPinned = false
    private var isVisible = false
    /// Another app's island (Shotput's) has the notch right now.
    private var isYielding = false
    private var yieldTask: Task<Void, Never>?
    private var handshakeObservers: [any NSObjectProtocol] = []

    /// Shotput's drops: what's being dragged, and the window that takes it.
    private let shotput = ShotputBridge.shared
    private let catcher = DropCatcher()
    private var dragCheck: Timer?
    private var dragPoll: Timer?
    private var dragPayload: ShotputBridge.Payload?
    private var dropTask: Task<Void, Never>?
    /// The island opened for the drag, so it closes again when the drag goes.
    private var openedForDrop = false
    /// Whether Shotput's tab was in the strip when last looked, to notice it arriving.
    private var hadShotputTab: Bool?

    init(model: AppModel, notch: NotchModel, menu: CloveMenu) {
        self.model = model
        self.notch = notch
        self.menu = menu

        let actions = NotchActions(
            open: { [weak self] block in self?.open(block) },
            close: { [weak self] in self?.close() },
            showMenu: { [weak self] in self?.showMenu() }
        )
        let root = NotchView()
            .environment(model)
            .environment(notch)
            .environment(\.notchActions, actions)
            .environment(\.closePanel, ClosePanelAction { [weak self] in self?.close() })

        let hosting = NotchHostingView(rootView: root)
        hosting.safeAreaRegions = []
        hosting.onRightClick = { [weak self] in self?.showMenu() }
        window.contentView = hosting

        let router = PanelKeyRouter(model: model, panel: window)
        router.onClose = { [weak self] in self?.close() }
        router.start()
        keyRouter = router

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reposition()
                self?.updateActiveTimer()
            }
        }
        installMouseMonitors()
        followActiveDisplay()
        listenForPartners()
        observeOpenState()
        hostShotput()
    }

    // MARK: - Sharing the notch

    private func listenForPartners() {
        let center = DistributedNotificationCenter.default()
        handshakeObservers = [
            center.addObserver(forName: NotchHandshake.shotputDidClaim, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.yield(true) }
            },
            center.addObserver(forName: NotchHandshake.shotputDidRelease, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.yield(false) }
            },
        ]
    }

    /// Folds back to the bare notch while a partner has claimed it: no ears,
    /// no hover, and moments wait in line. Releasing brings them back.
    private func yield(_ yielding: Bool) {
        yieldTask?.cancel()
        guard yielding != isYielding else {
            // A repeated claim restarts the safety timer.
            if yielding { startYieldTimeout() }
            return
        }
        isYielding = yielding
        if yielding {
            close()
            notch.clearMoments()
            notch.isYielding = true
            if notch.phase != .collapsed { notch.phase = .collapsed }
            window.ignoresMouseEvents = true
            startYieldTimeout()
        } else {
            notch.isYielding = false
            notch.resumeMoments()
            updatePointer(NSEvent.mouseLocation)
        }
    }

    private func startYieldTimeout() {
        yieldTask = Task { [weak self] in
            try? await Task.sleep(for: NotchHandshake.yieldTimeout)
            guard !Task.isCancelled else { return }
            self?.yield(false)
        }
    }

    /// Tells partners when Clove's island opens and closes.
    private func observeOpenState() {
        withObservationTracking {
            _ = notch.phase
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                NotchHandshake.post(self.notch.isExpanded ? NotchHandshake.cloveDidOpen : NotchHandshake.cloveDidClose)
                self.observeOpenState()
            }
        }
    }

    // MARK: - Showing

    /// Hidden until onboarding is done, so the notch doesn't announce an app
    /// you haven't met yet.
    func setVisible(_ visible: Bool) {
        isVisible = visible
        updateActiveTimer()
        updateShotputHosting()
        if visible {
            WindowBridge.shared.panelWindow = window
            reposition()
            window.orderFrontRegardless()
        } else {
            close()
            window.orderOut(nil)
        }
    }

    /// Pinned, the panel survives clicks elsewhere, so it can sit beside an
    /// editor while you work.
    func setPinned(_ pinned: Bool) {
        isPinned = pinned
    }

    private func reposition() {
        guard let geometry = NotchGeometry.current(placement: model.settings.islandPlacement) else { return }
        guard geometry != notch.geometry else { return }
        notch.geometry = geometry
        window.setFrame(geometry.windowFrame, display: true)
        window.appearance = NSAppearance(named: .darkAqua)
    }

    /// With the island on the display you're using, it moves when you switch
    /// apps or windows to another one. Only while it's closed: an open island
    /// never jumps out from under the pointer.
    private func followActiveDisplay() {
        let workspace = NSWorkspace.shared.notificationCenter
        activeObservers = [
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.moveToActiveDisplay() }
            },
            NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.moveToActiveDisplay() }
            },
        ]
    }

    /// Other apps' windows moving between displays don't notify, so following
    /// the active display means looking now and then. Only then: with the
    /// island on one display, Clove sleeps instead of waking every 1.5s.
    private func updateActiveTimer() {
        let needed = isVisible && model.settings.islandPlacement == .active && NSScreen.screens.count > 1
        if needed, activeTimer == nil {
            let timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.moveToActiveDisplay() }
            }
            timer.tolerance = 0.5
            activeTimer = timer
        } else if !needed {
            activeTimer?.invalidate()
            activeTimer = nil
        }
    }

    private func moveToActiveDisplay() {
        guard isVisible, model.settings.islandPlacement == .active,
              notch.phase == .collapsed, notch.moment == nil else { return }
        reposition()
    }

    func toggle() {
        if notch.phase == .open, notch.isFocused {
            close()
        } else {
            open(nil, focused: true)
        }
    }

    /// Opens on a tab (nil keeps the last one), focused or just to look.
    func open(_ block: PanelBlock? = nil, focused: Bool = true) {
        guard isVisible, !isYielding else { return }
        guard model.license.isUnlocked else {
            close()
            onLocked()
            return
        }
        cancelTimers()
        if let block, model.settings.stripTabs.contains(block) {
            model.settings.panelBlock = block
        }
        if notch.phase != .open {
            InsertTarget.captureCurrent()
            model.prepareForDisplay()
            Task { await model.running.refresh(known: model.knownServers) }
        }
        notch.clearMoments()
        model.isPanelVisible = true
        notch.phase = .open
        window.ignoresMouseEvents = false
        if focused { focus() } else { watchPeek() }
    }

    private func watchPeek() {
        guard peekWatch == nil else { return }
        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPeek() }
        }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        peekWatch = timer
    }

    private func stopWatchingPeek() {
        peekWatch?.invalidate()
        peekWatch = nil
    }

    private func checkPeek() {
        guard notch.phase == .open, !notch.isFocused else { return stopWatchingPeek() }
        // A drag on its way to the island is tracked on its own.
        guard dragPoll == nil, Date() > holdOpenUntil else { return }
        if !islandRect.insetBy(dx: -14, dy: -14).contains(NSEvent.mouseLocation) { close() }
    }

    /// Takes the keyboard, so search and arrows work. The island is a
    /// non-activating panel, so it gets keys without activating Clove: the app
    /// you were in stays frontmost, and Clove's own window can't steal focus.
    private func focus() {
        stopWatchingPeek()
        notch.isFocused = true
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        cancelTimers()
        stopWatchingPeek()
        let wasFocused = notch.isFocused
        let wasOpen = notch.phase == .open
        notch.isFocused = false
        if notch.phase != .collapsed {
            notch.phase = .collapsed
        }
        updatePointer(NSEvent.mouseLocation)
        if wasFocused, window.isKeyWindow {
            window.resignKey()
        }
        guard wasOpen else { return }
        // The tabs unload once the island has closed over them.
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled, self.notch.phase != .open else { return }
            self.model.isPanelVisible = false
        }
    }

    private func cancelTimers() {
        hoverTask?.cancel()
        collapseTask?.cancel()
        unloadTask?.cancel()
    }

    private func showMenu() {
        menu.popUp(at: NSEvent.mouseLocation)
    }

    // MARK: - Pointer

    private var islandRect: CGRect {
        notch.geometry?.hangingRect(notch.size) ?? .zero
    }

    /// The hardware notch itself, in the middle of the island's top strip.
    private var notchRect: CGRect {
        notch.geometry?.hangingRect(notch.notchSize) ?? .zero
    }

    /// The notch plus a sliver below it: reaching for the notch shouldn't need
    /// pixel-perfect aim, but passing beside it shouldn't open anything.
    private var hoverRect: CGRect {
        guard let geometry = notch.geometry else { return .zero }
        let size = CGSize(width: notch.size.width, height: notch.notchSize.height + 4)
        return geometry.hangingRect(size)
    }

    private func installMouseMonitors() {
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event, isLocal: false) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event, isLocal: true) }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func handle(_ event: NSEvent, isLocal: Bool) {
        guard isVisible, !isYielding else { return }
        let location = NSEvent.mouseLocation
        if event.type == .leftMouseDown, !isLocal { watchForDrag() }
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            guard notch.phase == .open else { break }
            let inIsland = isLocal && event.window === window
            if inIsland {
                // A click in a hovered island takes focus, so typing goes
                // there; once focused, clicking the notch itself closes it.
                if notch.isFocused, notchRect.contains(location) {
                    close()
                } else {
                    focus()
                }
            } else if !isPinned || !notch.isFocused {
                // Anywhere else: another app, the menu bar, Clove's own window.
                close()
            }
        default:
            break
        }
        updatePointer(location)
    }

    /// Keeps clicks falling through everywhere but the island, and opens or
    /// closes a hovered island as the pointer comes and goes.
    private func updatePointer(_ location: CGPoint) {
        let island = islandRect
        let overIsland = island.insetBy(dx: -2, dy: -2).contains(location)
        let overNotch = hoverRect.contains(location)
        window.ignoresMouseEvents = !(overIsland || overNotch)

        switch notch.phase {
        case .collapsed:
            let buttons = NSEvent.pressedMouseButtons
            if overNotch, buttons == 0, !isYielding, model.settings.notchOpensOnHover {
                guard hoverTask == nil else { return }
                hoverTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(140))
                    guard let self, !Task.isCancelled else { return }
                    self.hoverTask = nil
                    if self.hoverRect.contains(NSEvent.mouseLocation), self.notch.phase == .collapsed {
                        self.open(nil, focused: false)
                    }
                }
            } else {
                hoverTask?.cancel()
                hoverTask = nil
            }
        case .open where !notch.isFocused:
            // A little slack around the edge, so a pointer that drifts off for
            // a moment doesn't snap it shut.
            if island.insetBy(dx: -14, dy: -14).contains(location) {
                collapseTask?.cancel()
                collapseTask = nil
            } else if collapseTask == nil {
                collapseTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(200))
                    guard let self, !Task.isCancelled else { return }
                    self.collapseTask = nil
                    if self.notch.phase == .open, !self.notch.isFocused { self.close() }
                }
            }
        case .moment:
            // A half-open moment is already in reach: resting on it opens the
            // rest, the same as a click. One with its own button waits for
            // the click, so the button isn't whisked away.
            let buttons = NSEvent.pressedMouseButtons
            if overIsland, buttons == 0, notch.moment?.action == nil, model.settings.notchOpensOnHover {
                guard hoverTask == nil else { return }
                hoverTask = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(220))
                    guard let self, !Task.isCancelled else { return }
                    self.hoverTask = nil
                    if self.islandRect.contains(NSEvent.mouseLocation), self.notch.phase == .moment, self.notch.moment?.action == nil {
                        self.open(self.notch.moment?.tab ?? .now, focused: false)
                    }
                }
            } else {
                hoverTask?.cancel()
                hoverTask = nil
            }
        case .open:
            break
        }
    }
}

// MARK: - Shotput

extension NotchController {
    /// Shotput moves into the island as a tab while it's installed and the
    /// island is in the notch; it hears so, and stops drawing its own.
    fileprivate func hostShotput() {
        shotput.start()
        shotput.onPinned = { [weak self] pin in self?.announce(pin) }
        shotput.onShowPins = { [weak self] in
            guard let self, self.model.settings.showsShotputTab else { return }
            if self.notch.phase == .open, self.notch.tab == .shotput {
                self.close()
            } else {
                self.open(.shotput, focused: true)
            }
        }
        shotput.onDragCapture = { [weak self] id in self?.shotputCaptureDragged(id) }
        observeShotputHosting()
    }

    fileprivate func updateShotputHosting() {
        let hasTab = model.settings.showsShotputTab
        let isNotch = model.settings.accessMode == .notch
        shotput.setHosting(isVisible && isNotch && hasTab)
        defer { hadShotputTab = hasTab }
        if hadShotputTab == false, hasTab, isNotch, model.settings.hasCompletedOnboarding {
            showShotputArrived()
        }
    }

    /// The tab was just turned on, or Shotput was just installed: the island
    /// opens on it for a few seconds, so it's plain where Shotput went.
    private func showShotputArrived() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self, self.notch.phase != .open else { return }
            self.holdOpenUntil = Date().addingTimeInterval(3.5)
            self.open(.shotput, focused: false)
            try? await Task.sleep(for: .seconds(3.5))
            let isLooking = self.islandRect.insetBy(dx: -24, dy: -24).contains(NSEvent.mouseLocation)
            guard self.notch.phase == .open, self.notch.tab == .shotput, !isLooking else { return }
            self.close()
        }
    }

    /// Settings, or Shotput being installed or removed, can change it too.
    private func observeShotputHosting() {
        withObservationTracking {
            updateShotputHosting()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeShotputHosting() }
        }
    }

    /// Something was pinned in Shotput while the island was closed: it says
    /// so, with the thing itself.
    private func announce(_ pin: ShotputPin) {
        guard model.settings.showsShotputTab, notch.shotputDrop == nil else { return }
        notch.present(NotchMoment(
            symbol: "pin.fill",
            tone: .done,
            title: "Pinned to Shotput",
            detail: pin.title,
            duration: .seconds(3),
            image: shotput.picture(for: pin) ?? shotput.icon(for: pin),
            tab: .shotput
        ))
    }

    private var takesShotputDrops: Bool {
        isVisible && !isYielding && model.settings.accessMode == .notch
            && model.settings.showsShotputTab && shotput.takesCaptureDrops && model.license.isUnlocked
    }

    /// Something may be about to be dragged. While the button stays down,
    /// glance at the drag pasteboard every tenth of a second for up to a
    /// second: a drag that hasn't written it by then is moving a window or
    /// selecting text, not carrying anything.
    fileprivate func watchForDrag() {
        dragCheck?.invalidate()
        dragCheck = nil
        guard takesShotputDrops, shotput.takesFileDrops, dragPoll == nil else { return }
        let baseline = NSPasteboard(name: .drag).changeCount
        let started = Date()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDrag(since: baseline, started: started) }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        dragCheck = timer
    }

    private func checkDrag(since baseline: Int, started: Date) {
        guard NSEvent.pressedMouseButtons & 1 != 0, Date().timeIntervalSince(started) < 1.1 else {
            dragCheck?.invalidate()
            dragCheck = nil
            return
        }
        let pasteboard = NSPasteboard(name: .drag)
        // The dragging app writes the pasteboard a moment into the drag, so keep looking.
        guard pasteboard.changeCount != baseline else { return }
        dragCheck?.invalidate()
        dragCheck = nil
        if let payload = ShotputBridge.payload(from: pasteboard) { armDrop(payload) }
    }

    /// A Shotput preview is being dragged: it's pinned as the capture it is.
    private func shotputCaptureDragged(_ id: UUID) {
        guard takesShotputDrops else { return }
        if dragPoll != nil {
            dragPayload?.capture = id
            if let payload = notch.shotputDrop?.payload {
                var updated = payload
                updated.capture = id
                if case .targeted = notch.shotputDrop { notch.shotputDrop = .targeted(updated) } else { notch.shotputDrop = .near(updated) }
            }
        } else {
            armDrop(ShotputBridge.Payload(count: 1, capture: id))
        }
    }

    /// Follows the pointer while the button is down, sixty times a second,
    /// only for as long as something pinnable is being dragged.
    private func armDrop(_ payload: ShotputBridge.Payload) {
        dropTask?.cancel()
        dragPayload = payload
        dragPoll?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackDrag() }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragPoll = timer
        trackDrag()
    }

    private func trackDrag() {
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            dragReleased()
            return
        }
        guard let geometry = notch.geometry, let payload = dragPayload, !isYielding else { return }
        let location = NSEvent.mouseLocation
        // Heading for the notch: a generous reach below it, and once it's
        // open, the island itself with a little slack.
        let reach = geometry.hangingRect(CGSize(width: 600, height: notch.notchSize.height + 170))
        let isOpenForDrop = notch.shotputDrop?.payload != nil
        let near = reach.contains(location) || (isOpenForDrop && islandRect.insetBy(dx: -24, dy: -24).contains(location))

        if near, !isOpenForDrop {
            guard takesShotputDrops else { return }
            openedForDrop = notch.phase != .open
            if notch.phase == .open {
                model.settings.panelBlock = .shotput
            } else {
                open(.shotput, focused: false)
            }
            guard notch.phase == .open, notch.tab == .shotput else { return }
            notch.shotputDrop = .near(payload)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            showCatcher()
        } else if !near, isOpenForDrop {
            endDrop(closing: openedForDrop)
        }
    }

    /// The well takes the drop in a window of its own over the island, only
    /// while a drag is on: the island's canvas never catches a drag meant
    /// for the app beneath it.
    private func showCatcher() {
        catcher.onEnter = { [weak self] in self?.dropEntered() ?? [] }
        catcher.onExit = { [weak self] in self?.dropExited() }
        catcher.onDrop = { [weak self] pasteboard in self?.dropped(pasteboard) ?? false }
        let island = islandRect
        catcher.setFrame(CGRect(x: island.minX, y: island.minY - 10, width: island.width, height: island.height + 10), display: false)
        catcher.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
        catcher.orderFrontRegardless()
    }

    private func dropEntered() -> NSDragOperation {
        guard let payload = notch.shotputDrop?.payload else { return [] }
        if let id = payload.capture, shotput.isPinned(id) {
            notch.shotputDrop = .alreadyPinned
            return []
        }
        if case .near = notch.shotputDrop {
            notch.shotputDrop = .targeted(payload)
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        return .copy
    }

    private func dropExited() {
        switch notch.shotputDrop {
        case let .targeted(payload): notch.shotputDrop = .near(payload)
        case .alreadyPinned: notch.shotputDrop = dragPayload.map { .near($0) }
        default: break
        }
    }

    private func dropped(_ pasteboard: NSPasteboard) -> Bool {
        guard case let .targeted(payload) = notch.shotputDrop else { return false }
        catcher.orderOut(nil)
        if let id = payload.capture {
            shotput.pinCapture(id)
            finishDrop(pinned: 1)
            return true
        }
        guard let items = ShotputBridge.items(from: pasteboard) else {
            finishDrop(pinned: 0)
            return false
        }
        Task { finishDrop(pinned: await shotput.pin(items)) }
        return true
    }

    /// Says how it went, then gets out of the way: the new pins land in the
    /// grid as the well clears.
    private func finishDrop(pinned count: Int) {
        dropTask?.cancel()
        notch.shotputDrop = count > 0 ? .pinned(count) : .failed
        NSHapticFeedbackManager.defaultPerformer.perform(count > 0 ? .levelChange : .generic, performanceTime: .now)
        dropTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(count > 0 ? 900 : 1500))
            guard let self, !Task.isCancelled else { return }
            self.notch.shotputDrop = nil
            // Opened just for the drop: it stays while you look, and closes
            // once the pointer has moved on.
            guard self.openedForDrop else { return }
            self.openedForDrop = false
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, self.notch.phase == .open, !self.notch.isFocused,
                  !self.islandRect.insetBy(dx: -14, dy: -14).contains(NSEvent.mouseLocation) else { return }
            self.close()
        }
    }

    private func dragReleased() {
        dragPoll?.invalidate()
        dragPoll = nil
        dragPayload = nil
        // The drop lands just after the button comes up: give it that moment.
        dropTask?.cancel()
        dropTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard let self, !Task.isCancelled, self.notch.shotputDrop?.payload != nil || self.notch.shotputDrop == .alreadyPinned else { return }
            self.endDrop(closing: self.openedForDrop)
        }
    }

    private func endDrop(closing: Bool) {
        catcher.orderOut(nil)
        notch.shotputDrop = nil
        if closing {
            openedForDrop = false
            close()
        }
    }
}

/// Clear to the eye, but not to drags: a fully clear window lets them through.
private final class DropCatcher: NSPanel {
    var onEnter: () -> NSDragOperation = { [] }
    var onExit: () -> Void = {}
    var onDrop: (NSPasteboard) -> Bool = { _ in false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = NSColor.black.withAlphaComponent(0.001)
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        let target = Target()
        target.owner = self
        target.registerForDraggedTypes([.fileURL, .png, .tiff, .URL] + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        contentView = target
    }

    private final class Target: NSView {
        weak var owner: DropCatcher?

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { owner?.onEnter() ?? [] }
        override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { owner?.onEnter() ?? [] }
        override func draggingExited(_ sender: NSDraggingInfo?) { owner?.onExit() }
        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { owner?.onDrop(sender.draggingPasteboard) ?? false }
    }
}

/// Hosts the island and shows the menu on a right click anywhere on it.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    var onRightClick: () -> Void = {}

    /// A view with its own context menu (a port, a widget, a section) gets
    /// that menu; anywhere else, Clove's menu.
    override func rightMouseDown(with event: NSEvent) {
        if menu(for: event) != nil {
            super.rightMouseDown(with: event)
        } else {
            onRightClick()
        }
    }

    /// The island takes the first click even while another app is active, so
    /// a click on the notch opens it instead of only activating Clove.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
