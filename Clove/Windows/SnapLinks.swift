@preconcurrency import ApplicationServices
import AppKit

/// Keeps snapped windows fitted together: drag the edge of one and the others
/// make room. Drag one away by its title bar and it's let go.
///
/// Apps say when their windows change, so nothing runs until one does, and
/// then only while the mouse button is down.
@MainActor
final class SnapLinks {
    private struct Group {
        var windows: [CGWindowID: DesktopWindow]
        var frames: [CGWindowID: CGRect]
        let gap: CGFloat
        var limits: [CGWindowID: SnapLayout.Limits]
    }

    /// Reads the setting when it matters, so turning it off works at once.
    var isOn: () -> Bool = { true }

    private var groups: [Group] = []
    private var observers: [pid_t: Observer] = [:]
    private var drag: Task<Void, Never>?
    private var held: CGWindowID?
    private var hasNews = false

    private final class Observer: @unchecked Sendable {
        let observer: AXObserver
        init(_ observer: AXObserver) { self.observer = observer }
    }

    // MARK: - Who's together

    /// Call once windows have landed. A window is only ever in one group.
    func link(_ windows: [DesktopWindow], frames: [CGWindowID: CGRect], gap: CGFloat, limits: [CGWindowID: SnapLayout.Limits]) {
        unlink(windows.map(\.id))
        let placed = windows.filter { frames[$0.id] != nil }
        guard placed.count > 1 else { return tidy() }
        groups.append(Group(
            windows: Dictionary(placed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
            frames: frames.filter { id, _ in placed.contains { $0.id == id } }, gap: gap, limits: limits
        ))
        tidy()
        for window in placed { observe(window) }
    }

    func unlink(_ ids: [CGWindowID]) {
        if let held, ids.contains(held) { stop() }
        for index in groups.indices {
            for id in ids {
                groups[index].windows[id] = nil
                groups[index].frames[id] = nil
            }
        }
        tidy()
    }

    private func tidy() {
        groups.removeAll { $0.windows.count < 2 }
        let needed = Set(groups.flatMap { $0.windows.values.map(\.pid) })
        for (pid, observer) in observers where !needed.contains(pid) {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer.observer), .commonModes)
            observers[pid] = nil
        }
    }

    // MARK: - Hearing about it

    private func observe(_ window: DesktopWindow) {
        if observers[window.pid] == nil {
            var created: AXObserver?
            guard AXObserverCreate(window.pid, snapWindowChanged, &created) == .success, let created else { return }
            observers[window.pid] = Observer(created)
            // Common modes, or nothing is heard while one of Clove's own windows is dragged.
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        }
        guard let observer = observers[window.pid] else { return }
        let me = UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque())
        let listen: @Sendable () -> Void = {
            for name in [kAXWindowResizedNotification, kAXWindowMovedNotification, kAXUIElementDestroyedNotification] {
                // Already listening is fine: that's what it says the second time.
                AXObserverAddNotification(observer.observer, window.handle.element, name as CFString, UnsafeMutableRawPointer(bitPattern: me))
            }
        }
        // Asking waits for the app, so not here, unless the app is Clove.
        if window.pid == getpid() { listen() } else { DispatchQueue.global(qos: .userInitiated).async(execute: listen) }
    }

    fileprivate func changed(_ element: AXUIElement, _ name: String) {
        guard let window = groups.lazy.flatMap(\.windows.values).first(where: { CFEqual($0.handle.element, element) }) else { return }
        if name == kAXUIElementDestroyedNotification { return unlink([window.id]) }
        if let held {
            // The others move because of this one; only its own news counts.
            if held == window.id { hasNews = true }
            return
        }
        // Only a hand on the mouse. Everything else, Clove included, means what it does.
        guard isOn(), NSEvent.pressedMouseButtons & 1 != 0, !WindowMover.isMoving(window.id) else { return }
        held = window.id
        hasNews = true
        drag = Task { [weak self] in
            await self?.follow(window)
            guard !Task.isCancelled else { return }
            self?.held = nil
            self?.drag = nil
        }
    }

    private func stop() {
        drag?.cancel()
        drag = nil
        held = nil
    }

    // MARK: - Following

    private func follow(_ window: DesktopWindow) async {
        guard let start = groups.first(where: { $0.windows[window.id] != nil }), let old = start.frames[window.id] else { return }
        WindowMover.release(Array(start.windows.keys))

        // Anything that's been moved, minimized or left on another space since
        // sits this one out.
        let others = start.windows.values.filter { $0.id != window.id }
        var frames = await Self.inPlace(others, frames: start.frames)
        frames[window.id] = old
        guard frames.count > 1, !Task.isCancelled else { return }

        var targets: [CGWindowID: CGRect] = [:]
        var latest = old
        while NSEvent.pressedMouseButtons & 1 != 0, !Task.isCancelled {
            if hasNews {
                hasNews = false
                if let now = await Self.frame(of: window) {
                    latest = now
                    // Same size means it's being carried, not stretched.
                    if !now.hasSize(of: old) {
                        targets = SnapLayout.following(window.id, to: now, in: frames, gap: start.gap, limits: start.limits)
                        await Self.place(targets, of: others, from: frames)
                    }
                }
            }
            try? await Task.sleep(for: .milliseconds(8))
        }
        guard !Task.isCancelled else { return }

        // The last word can arrive just after the button comes up.
        try? await Task.sleep(for: .milliseconds(30))
        latest = await Self.frame(of: window) ?? latest
        guard !Task.isCancelled else { return }
        if latest.hasSize(of: old) {
            if !latest.isNear(old) { unlink([window.id]) }
            return
        }
        await settle(window, at: latest, others: others, frames: frames, in: start)
    }

    /// Everything to its exact place, and if a window wouldn't get that small,
    /// the edge goes back to where it does.
    private func settle(_ window: DesktopWindow, at frame: CGRect, others: [DesktopWindow], frames: [CGWindowID: CGRect], in group: Group) async {
        var limits = group.limits
        var final = frames
        for _ in 0..<2 {
            let targets = SnapLayout.following(window.id, to: frame, in: frames, gap: group.gap, limits: limits)
            final = frames.merging(targets) { $1 }
            if targets[window.id] == nil { final[window.id] = frame }
            let moves = ([window] + others).compactMap { window in targets[window.id].map { WindowMover.Move(window: window, frame: $0) } }
            let landed = await WindowMover.move(moves, animated: false)
            guard !Task.isCancelled else { return }
            let before = limits
            for move in moves {
                guard let got = landed[move.window.id] else { continue }
                final[move.window.id] = got
                if got.width > move.frame.width + 1 || got.height > move.frame.height + 1 {
                    limits[move.window.id] = (limits[move.window.id] ?? .init()).learning(asked: move.frame.size, got: got.size)
                }
            }
            if limits == before { break }
        }
        guard let index = groups.firstIndex(where: { $0.windows[window.id] != nil }) else { return }
        for (id, frame) in final where groups[index].windows[id] != nil { groups[index].frames[id] = frame }
        groups[index].limits = limits
    }

    // MARK: - Asking and telling, off the main thread

    private nonisolated static func frame(of window: DesktopWindow) async -> CGRect? {
        await Task.detached(priority: .userInitiated) { window.handle.frame }.value
    }

    private nonisolated static func inPlace(_ windows: [DesktopWindow], frames: [CGWindowID: CGRect]) async -> [CGWindowID: CGRect] {
        await Task.detached(priority: .userInitiated) {
            let visible = Set(DesktopWindows.onScreen())
            return windows.reduce(into: [:]) { result, window in
                guard visible.contains(window.id), let frame = frames[window.id], window.handle.frame?.isNear(frame) == true else { return }
                result[window.id] = frame
            }
        }.value
    }

    /// Side by side, so a slow app only holds itself up.
    private nonisolated static func place(_ targets: [CGWindowID: CGRect], of windows: [DesktopWindow], from frames: [CGWindowID: CGRect]) async {
        await withTaskGroup(of: Void.self) { group in
            for window in windows {
                guard let target = targets[window.id] else { continue }
                let old = frames[window.id] ?? target
                group.addTask(priority: .userInitiated) {
                    // Getting smaller first keeps it off its neighbours.
                    let shrinks = target.width < old.width || target.height < old.height
                    if shrinks { window.handle.setSize(target.size) }
                    window.handle.setOrigin(target.origin)
                    if !shrinks { window.handle.setSize(target.size) }
                }
            }
        }
    }
}

private extension CGRect {
    func hasSize(of other: CGRect) -> Bool {
        abs(width - other.width) < 2 && abs(height - other.height) < 2
    }
}

private func snapWindowChanged(_: AXObserver, element: AXUIElement, name: CFString, context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let me = UInt(bitPattern: context)
    let name = name as String
    // The observer runs on the main run loop, which is where `SnapLinks` lives.
    MainActor.assumeIsolated {
        guard let links = UnsafeRawPointer(bitPattern: me).map({ Unmanaged<SnapLinks>.fromOpaque($0).takeUnretainedValue() }) else { return }
        links.changed(element, name)
    }
}
