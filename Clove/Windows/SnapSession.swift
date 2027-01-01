import AppKit
import Observation

/// One press of the snap shortcut, from the first tap to letting go: which
/// windows there are, how they're laid out, and where everything would land.
@MainActor
@Observable
final class SnapSession {
    /// A place a window would take, drawn as a pane of glass.
    struct Ghost: Identifiable {
        let id: CGWindowID
        let pid: pid_t
        let title: String
        let frame: CGRect
        let isAnchor: Bool
    }

    let anchor: DesktopWindow
    /// Everything that could join it, the likeliest first.
    private(set) var candidates: [DesktopWindow]
    /// The usable part of each screen, the one you're on first.
    let areas: [CGRect]
    let gap: CGFloat
    /// What's known about the sizes windows agree to.
    private(set) var limits: [CGWindowID: SnapLayout.Limits]

    private(set) var selection = 0
    private(set) var arrangement: SnapArrangement
    private(set) var side: SnapLayout.Side?
    private(set) var spot = SnapSpot.fill
    private var screen = 0
    /// Your window's share, once you've changed it.
    private var chosenShare: CGFloat?

    init(anchor: DesktopWindow, candidates: [DesktopWindow], areas: [CGRect], gap: CGFloat, limits: [CGWindowID: SnapLayout.Limits] = [:]) {
        self.anchor = anchor
        self.candidates = candidates
        self.areas = areas
        self.gap = gap
        self.limits = limits
        arrangement = candidates.isEmpty ? .single : .pair
    }

    var area: CGRect { areas[screen] }
    private var isWide: Bool { area.width >= area.height }

    // MARK: - Choosing

    /// The ones there are enough windows for.
    var offered: [SnapArrangement] {
        SnapArrangement.allCases.filter { places(in: $0) != nil }
    }

    private func places(in arrangement: SnapArrangement) -> Int? {
        // "Every window" means the ones you can see.
        arrangement.places(of: 1 + (arrangement == .everything ? inView.count : candidates.count))
    }

    var picked: DesktopWindow? { candidates.indices.contains(selection) ? candidates[selection] : nil }

    /// The next window to join yours. On its own, yours goes between filling
    /// the screen and standing in the middle.
    func move(by step: Int) {
        if arrangement == .single {
            use(spot.isCentred ? .fill : .centre)
        } else if !candidates.isEmpty {
            selection = (selection + step + candidates.count) % candidates.count
        }
    }

    func pick(_ id: CGWindowID) {
        if let index = candidates.firstIndex(where: { $0.id == id }) { selection = index }
    }

    func use(_ arrangement: SnapArrangement) {
        guard arrangement != self.arrangement, offered.contains(arrangement) else { return }
        self.arrangement = arrangement
        chosenShare = nil
        // "On its own" would look like nothing happened if it began where it ended.
        spot = .fill
    }

    func use(_ spot: SnapSpot) {
        use(.single)
        self.spot = spot
        chosenShare = nil
    }

    func stepArrangement(by step: Int) {
        let offered = offered
        use(offered[((offered.firstIndex(of: arrangement) ?? 0) + step + offered.count) % offered.count])
    }

    enum Arrow { case up, down, left, right }

    func press(_ arrow: Arrow) {
        if arrangement == .single {
            if spot.isCentred { chosenShare = nil }
            switch arrow {
            case .up: spot.push(x: 0, y: -1)
            case .down: spot.push(x: 0, y: 1)
            case .left: spot.push(x: -1, y: 0)
            case .right: spot.push(x: 1, y: 0)
            }
            return
        }
        switch arrow {
        case .up: move(by: -1)
        case .down: move(by: 1)
        case .left: side = .leading
        case .right: side = .trailing
        }
    }

    private static let steps: [CGFloat] = [0.25, 1 / 3, 0.5, 2 / 3, 0.75]
    private static let centredSteps: [CGFloat] = [0.5, 0.6, 0.75, 0.9]

    /// Makes your window bigger or smaller, a clean step at a time.
    func resize(by step: Int) {
        if arrangement == .everything { return }
        if arrangement == .single, spot == .fill { spot = .centre }
        let steps = arrangement == .single && spot.isCentred ? Self.centredSteps : Self.steps
        let now = share
        if step > 0 {
            chosenShare = steps.first { $0 > now + 0.02 } ?? steps.last
        } else {
            chosenShare = steps.last { $0 < now - 0.02 } ?? steps.first
        }
    }

    func nextScreen() {
        screen = (screen + 1) % areas.count
    }

    /// Windows that turned up late join the end of the list.
    func add(_ late: [DesktopWindow]) {
        candidates += late.filter { window in window.id != anchor.id && !candidates.contains { $0.id == window.id } }
    }

    // MARK: - Where it all goes

    private var pairing: (share: CGFloat, side: SnapLayout.Side) {
        SnapLayout.pairing(anchor: anchor.frame, area: area, side: side, gap: gap)
    }

    /// Your window's share of the screen.
    var share: CGFloat {
        if let chosenShare { return chosenShare }
        return switch arrangement {
        case .pair: pairing.share
        case .single: spot.share
        default: arrangement.share
        }
    }

    /// Windows in view on your screen, in the order they're stacked, whatever
    /// order they're offered in.
    private var inView: [DesktopWindow] {
        candidates.filter { !$0.isMinimized && areas[0].contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            .sorted { $0.stackOrder < $1.stackOrder }
    }

    /// The windows being laid out, yours first, then the one you picked, then
    /// whatever you can see, then the rest.
    var windows: [DesktopWindow] {
        let places = places(in: arrangement) ?? 1
        var line = arrangement == .everything ? [] : [picked].compactMap(\.self)
        for window in inView + candidates where !line.contains(where: { $0.id == window.id }) { line.append(window) }
        return Array(([anchor] + line).prefix(places))
    }

    var moves: [WindowMover.Move] {
        let windows = windows
        if arrangement == .single {
            return [.init(window: anchor, frame: spot.frame(in: area, share: share, gap: gap, limits: limits[anchor.id] ?? .init()))]
        }
        let node = arrangement.node(count: windows.count, share: share, isWide: isWide)
        let isMirrored = arrangement != .everything && pairing.side == .leading
        let known = Dictionary(uniqueKeysWithValues: windows.enumerated().compactMap { index, window in limits[window.id].map { (index, $0) } })
        let frames = SnapLayout.solve(isMirrored ? node.mirrored : node, in: area, gap: gap, limits: known)
        return windows.enumerated().compactMap { index, window in
            frames[index].map { WindowMover.Move(window: window, frame: $0) }
        }
    }

    var ghosts: [Ghost] {
        moves.map { Ghost(id: $0.window.id, pid: $0.window.pid, title: $0.window.title, frame: $0.frame, isAnchor: $0.window.id == anchor.id) }
    }

    /// Takes in how windows really landed. Returns the moves that put it right,
    /// or nothing when everyone did as they were told.
    func settle(_ landed: [CGWindowID: CGRect]) -> [WindowMover.Move] {
        var learned = limits
        for move in moves {
            guard let got = landed[move.window.id] else { continue }
            let limit = (learned[move.window.id] ?? .init()).learning(asked: move.frame.size, got: got.size)
            learned[move.window.id] = limit == .init() ? nil : limit
        }
        guard learned != limits else { return [] }
        limits = learned
        return moves.filter { landed[$0.window.id]?.isNear($0.frame) == false }
    }
}

/// Which window comes next. Tapping again and again should walk through them
/// all, though each snap brings the last one to the front.
struct SnapRotation {
    private var anchor: CGWindowID?
    private var used: [CGWindowID] = []

    mutating func order(_ ids: [CGWindowID], anchor: CGWindowID) -> [CGWindowID] {
        if anchor != self.anchor {
            self.anchor = anchor
            used = []
        }
        used.removeAll { !ids.contains($0) }
        return ids.filter { !used.contains($0) } + used
    }

    mutating func use(_ id: CGWindowID) {
        used.removeAll { $0 == id }
        used.append(id)
    }
}
