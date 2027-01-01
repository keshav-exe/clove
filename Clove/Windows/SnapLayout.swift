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

    struct Pair: Equatable, Sendable {
        let anchor: CGRect
        let partner: CGRect
        let side: Side
    }

    /// Shares an area between the window you're in and the one joining it.
    /// Yours keeps its size when it's already settled against an edge, or the
    /// nearest clean split; the other takes all the space that's left.
    static func pair(anchor: CGRect, area: CGRect, side: Side? = nil, gap: CGFloat = 0) -> Pair {
        let isWide = area.width >= area.height
        let start = isWide ? area.minX : area.minY
        let length = isWide ? area.width : area.height
        let low = isWide ? anchor.minX : anchor.minY
        let high = isWide ? anchor.maxX : anchor.maxY

        let share = (high - low) / length
        let side = side ?? (start + length - high >= low - start - 1 ? .trailing : .leading)
        // Measured to the split itself, or the gap would shave a little off every time.
        let settledShare = (low - start <= gap + 12 ? high + gap / 2 - start : start + length - low + gap / 2) / length
        let isSettled = isSettled(anchor, in: area, isWide: isWide, gap: gap) && (0.2...0.8).contains(settledShare)
        let fraction = isSettled ? settledShare : cleanSplit(share)

        let anchorLength = (length * fraction).rounded()
        let near = { (size: CGFloat) in strip(area, from: 0, length: size, isWide: isWide) }
        let far = { (size: CGFloat) in strip(area, from: length - size, length: size, isWide: isWide) }
        let rects = side == .trailing ? (near(anchorLength), far(length - anchorLength)) : (far(anchorLength), near(length - anchorLength))
        return Pair(anchor: inset(rects.0, in: area, gap: gap), partner: inset(rects.1, in: area, gap: gap), side: side)
    }

    /// Every window at once: yours first and biggest, the rest sharing what's left.
    static func tiles(count: Int, area: CGRect, gap: CGFloat = 0) -> [CGRect] {
        guard count > 0 else { return [] }
        let isWide = area.width >= area.height
        let rects: [CGRect]
        switch count {
        case 1:
            rects = [area]
        case 2, 3:
            let length = isWide ? area.width : area.height
            let half = (length / 2).rounded()
            let rest = strip(area, from: half, length: length - half, isWide: isWide)
            rects = [strip(area, from: 0, length: half, isWide: isWide)] + split(rest, into: count - 1, isWide: !isWide)
        default:
            let rows = isWide ? 2 : Int((Double(count) / 2).rounded(.up))
            // Earlier rows take fewer windows, so yours never ends up smaller.
            let base = count / rows, extra = count % rows
            rects = split(area, into: rows, isWide: false).enumerated().flatMap { index, row in
                split(row, into: base + (index >= rows - extra ? 1 : 0), isWide: true)
            }
        }
        return rects.map { inset($0, in: area, gap: gap) }
    }

    /// After a move: a window that wouldn't get as small as asked keeps its
    /// size, and the other makes room, so they never overlap.
    static func makingRoom(_ pair: Pair, partnerSize: CGSize, area: CGRect, gap: CGFloat = 0) -> Pair? {
        let isWide = area.width >= area.height
        let over = isWide ? partnerSize.width - pair.partner.width : partnerSize.height - pair.partner.height
        guard over > 1 else { return nil }
        let room = isWide ? pair.anchor.width : pair.anchor.height
        guard room - over > (isWide ? area.width : area.height) * 0.2 else { return nil }
        var anchor = pair.anchor, partner = pair.partner
        if isWide {
            anchor.size.width -= over
            partner.size.width += over
            if pair.side == .trailing { partner.origin.x -= over } else { anchor.origin.x += over }
        } else {
            anchor.size.height -= over
            partner.size.height += over
            if pair.side == .trailing { partner.origin.y -= over } else { anchor.origin.y += over }
        }
        return Pair(anchor: anchor, partner: partner, side: pair.side)
    }

    // MARK: - Pieces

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

    private static func strip(_ area: CGRect, from offset: CGFloat, length: CGFloat, isWide: Bool) -> CGRect {
        isWide
            ? CGRect(x: area.minX + offset, y: area.minY, width: length, height: area.height)
            : CGRect(x: area.minX, y: area.minY + offset, width: area.width, height: length)
    }

    private static func split(_ area: CGRect, into count: Int, isWide: Bool) -> [CGRect] {
        let length = isWide ? area.width : area.height
        let edges = (0...max(count, 1)).map { (length * CGFloat($0) / CGFloat(max(count, 1))).rounded() }
        return zip(edges, edges.dropFirst()).map { strip(area, from: $0, length: $1 - $0, isWide: isWide) }
    }

    /// A full gap at the screen's edges, half at each shared one.
    private static func inset(_ rect: CGRect, in area: CGRect, gap: CGFloat) -> CGRect {
        guard gap > 0 else { return rect }
        let left = abs(rect.minX - area.minX) < 1 ? gap : gap / 2
        let right = abs(rect.maxX - area.maxX) < 1 ? gap : gap / 2
        let top = abs(rect.minY - area.minY) < 1 ? gap : gap / 2
        let bottom = abs(rect.maxY - area.maxY) < 1 ? gap : gap / 2
        return CGRect(x: rect.minX + left, y: rect.minY + top, width: rect.width - left - right, height: rect.height - top - bottom)
    }
}
