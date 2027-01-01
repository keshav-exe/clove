import CoreGraphics

/// The ways to lay windows out, in the order the picker offers them.
enum SnapArrangement: String, CaseIterable, Sendable {
    case pair, stack, columns, grid, everything, single

    var title: String {
        switch self {
        case .pair: "Side by side"
        case .stack: "One big, two stacked"
        case .columns: "Three columns"
        case .grid: "Four corners"
        case .everything: "Every window"
        case .single: "Just this window"
        }
    }

    static let mostWindows = 6

    /// How many windows it lays out, when there are this many to choose from.
    /// Nil when there are too few, or another one already does the same.
    func places(of available: Int) -> Int? {
        switch self {
        case .pair: available >= 2 ? 2 : nil
        case .stack, .columns: available >= 3 ? 3 : nil
        case .grid: available >= 4 ? 4 : nil
        case .everything: available >= 5 ? min(available, Self.mostWindows) : nil
        case .single: 1
        }
    }

    /// Your window's share before you change it.
    var share: CGFloat { self == .columns ? 1 / 3 : 1 / 2 }

    /// The panes, with yours first. On a tall screen it's all turned on its side.
    func node(count: Int, share: CGFloat, isWide: Bool) -> SnapLayout.Node {
        typealias Node = SnapLayout.Node
        func split(_ mine: Node, _ rest: [Node]) -> Node {
            .split(isWide: isWide, [.init(share: share, node: mine)] + rest.map { .init(share: (1 - share) / CGFloat(rest.count), node: $0) })
        }
        switch self {
        case .single: return .window(0)
        case .pair: return split(.window(0), [.window(1)])
        case .stack: return split(.window(0), [.even(isWide: !isWide, [.window(1), .window(2)])])
        case .columns: return split(.window(0), [.window(1), .window(2)])
        case .grid:
            return split(.even(isWide: !isWide, [.window(0), .window(3)]), [.even(isWide: !isWide, [.window(1), .window(2)])])
        case .everything:
            // The first row takes fewer, so yours never ends up the smallest.
            let first = count / 2
            return .even(isWide: !isWide, [
                .even(isWide: isWide, (0..<first).map(Node.window)),
                .even(isWide: isWide, (first..<count).map(Node.window)),
            ])
        }
    }
}

/// Where one window on its own goes. Arrows push it to an edge, then into a
/// corner; the opposite arrow brings it back.
struct SnapSpot: Equatable, Sendable {
    /// -1 is left or top, 1 is right or bottom, and 0 fills that direction.
    private(set) var x = 0
    private(set) var y = 0
    var isCentred = false

    static let fill = SnapSpot()
    static let left = SnapSpot(x: -1)
    static let right = SnapSpot(x: 1)
    static let centre = SnapSpot(isCentred: true)

    mutating func push(x dx: Int, y dy: Int) {
        isCentred = false
        x = min(max(x + dx, -1), 1)
        y = min(max(y + dy, -1), 1)
    }

    /// Filled and centred come in their own sizes; halves and corners follow the share.
    var share: CGFloat { isCentred ? 3 / 4 : 1 / 2 }

    func frame(in area: CGRect, share: CGFloat, gap: CGFloat, limits: SnapLayout.Limits = .init()) -> CGRect {
        let inner = area.insetBy(dx: gap, dy: gap)
        let length = { (place: Int, full: CGFloat, low: CGFloat, high: CGFloat) in
            let wanted = isCentred ? full * share : place == 0 ? full : full * share - gap / 2
            return min(max(wanted, low), high, full).rounded()
        }
        let size = CGSize(
            width: length(x, inner.width, limits.min.width, limits.max.width),
            height: length(y, inner.height, limits.min.height, limits.max.height)
        )
        // Held to its edge; in the middle when it can't fill the space.
        let origin = { (place: Int, near: CGFloat, full: CGFloat, size: CGFloat) in
            switch isCentred ? 0 : place {
            case -1: near
            case 1: near + full - size
            default: (near + (full - size) / 2).rounded()
            }
        }
        return CGRect(
            x: origin(x, inner.minX, inner.width, size.width), y: origin(y, inner.minY, inner.height, size.height),
            width: size.width, height: size.height
        )
    }
}
