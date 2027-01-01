import AppKit
import Observation

/// One press of the snap shortcut, from the first tap to letting go: which
/// windows there are, which one is picked, and where everything would land.
@MainActor
@Observable
final class SnapSession {
    /// A place a window would take, drawn as a pane of glass.
    struct Ghost: Identifiable {
        let id: CGWindowID
        let frame: CGRect
        let isAnchor: Bool
    }

    let anchor: DesktopWindow
    /// Everything that could join it, the likeliest first.
    private(set) var candidates: [DesktopWindow]
    /// Windows in view on the same screen, yours first.
    let tileable: [DesktopWindow]
    /// The screen's usable area.
    let area: CGRect
    let gap: CGFloat
    /// Windows that wouldn't go any smaller before, so they get their room at once.
    let floors: [CGWindowID: CGSize]
    private(set) var selection = 0
    private(set) var side: SnapLayout.Side?

    static let maxTiles = 6

    init(anchor: DesktopWindow, candidates: [DesktopWindow], area: CGRect, gap: CGFloat, floors: [CGWindowID: CGSize] = [:]) {
        self.floors = floors
        self.anchor = anchor
        self.candidates = candidates
        self.area = area
        self.gap = gap
        let inView = candidates.filter { !$0.isMinimized && !$0.isFullScreen && area.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            // In the order they're stacked, whatever order they're offered in.
            .sorted { $0.stackOrder < $1.stackOrder }
        tileable = Array(([anchor] + inView).prefix(Self.maxTiles))
    }

    /// With three or more windows out, the last choice places them all.
    var offersAll: Bool { tileable.count > 2 }
    var choices: Int { candidates.count + (offersAll ? 1 : 0) }
    var picksAll: Bool { selection >= candidates.count }
    var picked: DesktopWindow? { candidates.indices.contains(selection) ? candidates[selection] : nil }

    func move(by step: Int) {
        guard choices > 0 else { return }
        selection = (selection + step + choices) % choices
    }

    /// Windows that turned up late join the end of the list. What's picked stays picked.
    func add(_ late: [DesktopWindow]) {
        let new = late.filter { window in window.id != anchor.id && !candidates.contains { $0.id == window.id } }
        if picksAll { selection += new.count }
        candidates += new
    }

    func pickAll() {
        if offersAll { selection = candidates.count }
    }

    func put(on side: SnapLayout.Side) {
        self.side = side
    }

    var pair: SnapLayout.Pair {
        let pair = SnapLayout.pair(anchor: anchor.frame, area: area, side: side, gap: gap)
        guard let picked, let floor = floors[picked.id] else { return pair }
        return SnapLayout.makingRoom(pair, partnerSize: floor, area: area, gap: gap) ?? pair
    }

    var moves: [WindowMover.Move] {
        if picksAll {
            let frames = SnapLayout.tiles(count: tileable.count, area: area, gap: gap)
            return zip(tileable, frames).map { WindowMover.Move(window: $0, frame: $1) }
        }
        guard let picked else { return [] }
        let pair = pair
        return [.init(window: anchor, frame: pair.anchor), .init(window: picked, frame: pair.partner)]
    }

    var ghosts: [Ghost] {
        moves.map { Ghost(id: $0.window.id, frame: $0.frame, isAnchor: $0.window.id == anchor.id) }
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
