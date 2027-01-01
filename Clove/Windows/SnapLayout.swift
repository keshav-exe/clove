import CoreGraphics

/// Where windows go when they snap. Frames count down from the top left of
/// the main screen, the way Accessibility reports them.
enum SnapLayout {
    enum Side: Equatable, Sendable {
        /// Left, or the top of a tall screen.
        case leading
        /// Right, or the bottom of a tall screen.
        case trailing
    }

    /// How small and how big a window agrees to be. Apps don't say, so these
    /// are learned from the times one wouldn't take the size it was given.
    struct Limits: Equatable, Sendable {
        var min = CGSize.zero
        var max = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)

        /// What's left of them after seeing the window at a size they rule out.
        func allowing(_ size: CGSize) -> Limits {
            Limits(
                min: CGSize(width: size.width < min.width - 1 ? 0 : min.width, height: size.height < min.height - 1 ? 0 : min.height),
                max: CGSize(width: size.width > max.width + 1 ? .infinity : max.width, height: size.height > max.height + 1 ? .infinity : max.height)
            )
        }

        /// Asked for one size, it took another. A few points under is only a
        /// terminal keeping to whole rows, not a limit.
        func learning(asked: CGSize, got: CGSize) -> Limits {
            var limits = self
            if got.width > asked.width + 1 { limits.min.width = got.width }
            if got.height > asked.height + 1 { limits.min.height = got.height }
            if got.width < asked.width - 24 { limits.max.width = got.width }
            if got.height < asked.height - 24 { limits.max.height = got.height }
            return limits
        }
    }

    /// Panes inside panes. Windows are numbered, and yours is 0.
    indirect enum Node: Sendable {
        case window(Int)
        case split(isWide: Bool, [Pane])

        struct Pane: Sendable {
            let share: CGFloat
            let node: Node
        }

        static func even(isWide: Bool, _ nodes: [Node]) -> Node {
            .split(isWide: isWide, nodes.map { Pane(share: 1, node: $0) })
        }

        /// The same panes the other way round, at the outermost split.
        var mirrored: Node {
            switch self {
            case .window: self
            case .split(let isWide, let panes): .split(isWide: isWide, panes.reversed())
            }
        }
    }

    // MARK: - Solving

    /// Lays the panes out. A window that can't be as small, or as big, as its
    /// share gets what it needs, and the others split the difference.
    static func solve(_ node: Node, in area: CGRect, gap: CGFloat = 0, limits: [Int: Limits] = [:]) -> [Int: CGRect] {
        var frames: [Int: CGRect] = [:]
        // Half a gap off the screen and half off each window: a full one everywhere.
        place(node, in: area.insetBy(dx: gap / 2, dy: gap / 2), gap: gap, limits: limits, into: &frames)
        return frames
    }

    private static func place(_ node: Node, in rect: CGRect, gap: CGFloat, limits: [Int: Limits], into frames: inout [Int: CGRect]) {
        switch node {
        case .window(let index):
            frames[index] = rect.insetBy(dx: gap / 2, dy: gap / 2)
        case .split(let isWide, let panes):
            let bounds = panes.map { range($0.node, isWide: isWide, gap: gap, limits: limits) }
            let lengths = share(isWide ? rect.width : rect.height, panes.map(\.share), within: bounds)
            var offset: CGFloat = 0
            for (pane, length) in zip(panes, lengths) {
                // Rounded as edges, so the last one always ends on the area's.
                let start = offset.rounded(), end = (offset + length).rounded()
                let slot = isWide
                    ? CGRect(x: rect.minX + start, y: rect.minY, width: end - start, height: rect.height)
                    : CGRect(x: rect.minX, y: rect.minY + start, width: rect.width, height: end - start)
                place(pane.node, in: slot, gap: gap, limits: limits, into: &frames)
                offset += length
            }
        }
    }

    /// The least and the most a pane can take up along one direction.
    private static func range(_ node: Node, isWide: Bool, gap: CGFloat, limits: [Int: Limits]) -> ClosedRange<CGFloat> {
        switch node {
        case .window(let index):
            guard let limit = limits[index] else { return 0...CGFloat.infinity }
            let low = isWide ? limit.min.width : limit.min.height
            let high = isWide ? limit.max.width : limit.max.height
            return (low + gap)...Swift.max(low + gap, high + gap)
        case .split(let direction, let panes):
            let ranges = panes.map { range($0.node, isWide: isWide, gap: gap, limits: limits) }
            guard direction == isWide else {
                return (ranges.map(\.lowerBound).max() ?? 0)...(ranges.map(\.upperBound).max() ?? .infinity)
            }
            return ranges.map(\.lowerBound).reduce(0, +)...ranges.map(\.upperBound).reduce(0, +)
        }
    }

    /// Divides a length by shares, keeping everyone within their bounds.
    static func share(_ total: CGFloat, _ shares: [CGFloat], within bounds: [ClosedRange<CGFloat>]) -> [CGFloat] {
        let least = bounds.map(\.lowerBound).reduce(0, +)
        // Not enough room for everyone: all give up the same part.
        guard least < total else { return bounds.map { $0.lowerBound * total / Swift.max(least, 1) } }

        var lengths = [CGFloat](repeating: 0, count: shares.count)
        var open = Set(shares.indices)
        while !open.isEmpty {
            let left = total - shares.indices.filter { !open.contains($0) }.map { lengths[$0] }.reduce(0, +)
            let weight = open.map { shares[$0] }.reduce(0, +)
            var excess: CGFloat = 0
            for index in open {
                let wanted = left * shares[index] / weight
                lengths[index] = Swift.min(Swift.max(wanted, bounds[index].lowerBound), bounds[index].upperBound)
                excess += lengths[index] - wanted
            }
            if abs(excess) < 0.01 { break }
            // Settle those who pushed the total off, then share out again.
            let settled = open.filter { index in
                excess > 0 ? lengths[index] == bounds[index].lowerBound : lengths[index] == bounds[index].upperBound
            }
            if settled.isEmpty { break }
            open.subtract(settled)
        }
        return lengths
    }

    // MARK: - Two windows

    /// Your window's share of the screen, and the side left for the other one.
    /// Yours keeps its size when it's already settled against an edge, or
    /// takes the nearest clean split.
    static func pairing(anchor: CGRect, area: CGRect, side: Side? = nil, gap: CGFloat = 0) -> (share: CGFloat, side: Side) {
        let isWide = area.width >= area.height
        let start = isWide ? area.minX : area.minY
        let length = isWide ? area.width : area.height
        let low = isWide ? anchor.minX : anchor.minY
        let high = isWide ? anchor.maxX : anchor.maxY

        let side = side ?? (start + length - high >= low - start - 1 ? .trailing : .leading)
        // Measured to the split itself, or the gap would shave a little off every time.
        let reach = low - start <= gap + 12 ? high - start : start + length - low
        let settledShare = reach / (length - gap)
        let isSettled = isSettled(anchor, in: area, isWide: isWide, gap: gap) && (0.2...0.8).contains(settledShare)
        return (isSettled ? settledShare : cleanSplit((high - low) / length), side)
    }

    private static func cleanSplit(_ share: CGFloat) -> CGFloat {
        guard (0.28...0.72).contains(share) else { return 0.5 }
        return [CGFloat(1) / 2, 1 / 3, 2 / 3].min { abs($0 - share) < abs($1 - share) } ?? 0.5
    }

    /// Against one edge and filling the screen the other way, as after a snap.
    private static func isSettled(_ frame: CGRect, in area: CGRect, isWide: Bool, gap: CGFloat) -> Bool {
        let slack = gap + 12
        let touches = isWide
            ? abs(frame.minX - area.minX) <= slack || abs(frame.maxX - area.maxX) <= slack
            : abs(frame.minY - area.minY) <= slack || abs(frame.maxY - area.maxY) <= slack
        let spans = isWide ? frame.height >= area.height - slack * 2 : frame.width >= area.width - slack * 2
        return touches && spans
    }

    // MARK: - Resizing together

    /// One window was resized by hand. Everything along the edge that moved
    /// comes with it: windows across the edge make room or fill in, and windows
    /// lined up on the same side stay lined up. Returns where every window that
    /// has to change should be, the resized one too if it went further than the
    /// others can give.
    static func following(_ id: CGWindowID, to new: CGRect, in frames: [CGWindowID: CGRect], gap: CGFloat, limits: [CGWindowID: Limits] = [:]) -> [CGWindowID: CGRect] {
        guard let old = frames[id] else { return [:] }
        var result = frames
        result[id] = new
        for isWide in [true, false] {
            for isFar in [true, false] {
                let span = { (rect: CGRect) in isWide ? (near: rect.minX, far: rect.maxX) : (near: rect.minY, far: rect.maxY) }
                let was = isFar ? span(old).far : span(old).near
                let now = isFar ? span(new).far : span(new).near
                guard abs(now - was) > 1 else { continue }
                let slack = gap / 2 + 4
                // Across the gap, facing the edge that moved.
                let facing = frames.filter { $0.key != id && abs((isFar ? span($0.value).near - gap : span($0.value).far + gap) - was) <= slack }
                guard !facing.isEmpty else { continue }
                let aligned = frames.filter { $0.key == id || abs((isFar ? span($0.value).far : span($0.value).near) - was) <= slack }

                let least = { (id: CGWindowID) in
                    let limit = limits[id]?.min ?? .zero
                    return Swift.max(isWide ? limit.width : limit.height, 160)
                }
                // As far as the edge can go before someone's too small.
                var edge = now
                for (id, frame) in facing {
                    edge = isFar ? Swift.min(edge, span(frame).far - least(id) - gap) : Swift.max(edge, span(frame).near + least(id) + gap)
                }
                for (id, frame) in aligned {
                    edge = isFar ? Swift.max(edge, span(frame).near + least(id)) : Swift.min(edge, span(frame).far - least(id))
                }
                for id in facing.keys { result[id]?.set(isFar ? .near : .far, isWide: isWide, to: isFar ? edge + gap : edge - gap) }
                for id in aligned.keys { result[id]?.set(isFar ? .far : .near, isWide: isWide, to: edge) }
            }
        }
        return result.filter { $0.key == id ? $0.value != new : $0.value != frames[$0.key] }
    }
}

private extension CGRect {
    enum Edge { case near, far }

    mutating func set(_ edge: Edge, isWide: Bool, to value: CGFloat) {
        switch (edge, isWide) {
        case (.near, true): self = CGRect(x: value, y: minY, width: maxX - value, height: height)
        case (.far, true): size.width = value - minX
        case (.near, false): self = CGRect(x: minX, y: value, width: width, height: maxY - value)
        case (.far, false): size.height = value - minY
        }
    }
}
