@preconcurrency import ApplicationServices
import AppKit
import os

/// Glides windows to their places. Each window moves on a queue of its own
/// and follows the clock, not a count of steps: an app that's slow to resize
/// draws fewer frames, but every window still lands at the same moment.
enum WindowMover {
    struct Move: Sendable {
        let window: DesktopWindow
        let frame: CGRect
    }

    static let duration: CFTimeInterval = 0.24

    /// The latest move of each window. A newer one takes over from wherever
    /// the window has got to, so nothing ever waits for an animation.
    private static let tickets = OSAllocatedUnfairLock(initialState: [CGWindowID: Int]())

    /// Moves windows and returns the frames they actually took: apps can
    /// refuse to get smaller than they like.
    @discardableResult
    static func move(_ moves: [Move], animated: Bool) async -> [CGWindowID: CGRect] {
        await withTaskGroup(of: (CGWindowID, CGRect?).self) { group in
            for move in moves {
                let ticket = tickets.withLock { all in
                    all[move.window.id, default: 0] += 1
                    return all[move.window.id, default: 0]
                }
                group.addTask {
                    await withCheckedContinuation { done in
                        DispatchQueue.global(qos: .userInteractive).async {
                            done.resume(returning: (move.window.id, glide(move, ticket: ticket, animated: animated)))
                        }
                    }
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    private static func glide(_ move: Move, ticket: Int, animated: Bool) -> CGRect? {
        let handle = move.window.handle
        let isCurrent = { tickets.withLock { $0[move.window.id] == ticket } }

        // Some apps animate every change themselves while this is on, and the
        // two animations fight.
        let app = WindowHandle(element: AXUIElementCreateApplication(move.window.pid))
        let enhanced = app.value("AXEnhancedUserInterface", as: Bool.self) ?? false
        if enhanced { app.set("AXEnhancedUserInterface", kCFBooleanFalse) }
        defer { if enhanced { app.set("AXEnhancedUserInterface", kCFBooleanTrue) } }

        if animated, !move.window.isMinimized, let from = handle.frame, from != move.frame {
            let sizeChanges = from.size != move.frame.size
            let start = CACurrentMediaTime()
            var next = start
            var height = from.height
            while isCurrent() {
                let time = CACurrentMediaTime() - start
                guard time < duration else { break }
                let frame = blend(from, move.frame, progress(time / duration))
                // Shrink before moving and grow after: a window pushed past
                // the edge of the screen on the way is clamped by macOS, and stays so.
                let shrinks = frame.height < height
                if sizeChanges, shrinks { handle.setSize(frame.size) }
                handle.setOrigin(frame.origin)
                if sizeChanges, !shrinks { handle.setSize(frame.size) }
                height = frame.height
                next = max(next + 1.0 / 120, CACurrentMediaTime())
                Thread.sleep(forTimeInterval: max(0, next - CACurrentMediaTime()))
            }
        }
        guard isCurrent() else { return nil }
        place(handle, at: move.frame)
        if move.window.isMinimized { handle.set(kAXMinimizedAttribute, kCFBooleanFalse) }
        // An app still catching up on the glide can drop the last word, so check.
        // The same answer twice is an app that won't go any smaller.
        var landed = handle.frame
        for _ in 0..<3 where landed?.isNear(move.frame) != true {
            Thread.sleep(forTimeInterval: 0.016)
            guard isCurrent() else { return nil }
            place(handle, at: move.frame)
            let now = handle.frame
            if now == landed { break }
            landed = now
        }
        // A clamp can also arrive after the answer. Nobody waits for this one.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.06) {
            if tickets.withLock({ $0[move.window.id] == ticket }), let frame = handle.frame, !frame.isNear(move.frame) {
                place(handle, at: move.frame)
            }
        }
        return landed
    }

    /// Size first, or a window too big for its new spot is pushed back on
    /// screen; and once more, in case the old spot held it back.
    private static func place(_ handle: WindowHandle, at frame: CGRect) {
        handle.setSize(frame.size)
        handle.setOrigin(frame.origin)
        handle.setSize(frame.size)
    }

    /// A spring with no bounce, already moving when it starts: the window jumps
    /// at the key and spends the rest of the time easing into place. One that
    /// overshot would hang off the screen.
    static func progress(_ t: Double) -> Double {
        guard t < 1 else { return 1 }
        let rate = 7.5, push = 5.0
        let value = { (t: Double) in 1 - (1 + (rate - push) * t) * exp(-rate * t) }
        return value(max(t, 0)) / value(1)
    }

    private static func blend(_ a: CGRect, _ b: CGRect, _ t: Double) -> CGRect {
        let mix = { (x: CGFloat, y: CGFloat) in (x + (y - x) * t).rounded() }
        // Blend the edges, so a side that isn't moving doesn't shimmer.
        let left = mix(a.minX, b.minX), top = mix(a.minY, b.minY)
        return CGRect(x: left, y: top, width: mix(a.maxX, b.maxX) - left, height: mix(a.maxY, b.maxY) - top)
    }
}

private extension CGRect {
    func isNear(_ other: CGRect) -> Bool {
        abs(minX - other.minX) < 2 && abs(minY - other.minY) < 2 && abs(width - other.width) < 2 && abs(height - other.height) < 2
    }
}
