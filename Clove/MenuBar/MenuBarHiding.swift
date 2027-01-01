import CoreGraphics
import Foundation

/// The rules for hiding menu bar icons with nothing but wide status items.
/// macOS lays icons out from the right; when they run out of room, everything
/// from there leftwards is hidden. A wide separator uses the room up.
///
/// macOS 27 leaves out any single item wider than half the screen, and then
/// hides nothing. So each item stays just under that, and screens with more
/// room to fill get extra spacers between the arrow and the separator.
enum MenuBarHiding {
    struct Screen: Equatable, Sendable {
        let width: CGFloat
        /// Room for icons: right of the notch, or the whole width without one.
        let iconRoom: CGFloat
    }

    enum Problem: Equatable, Sendable {
        /// The divider sits right of the arrow, so hiding would take the arrow too.
        case dividerMisplaced
        /// macOS kept the icons on screen anyway.
        case didNotHide
        /// Icons sit between the line and the arrow, and only Accessibility can move them.
        case iconsBetween
    }

    /// What macOS adds around an item's own length.
    static let itemPadding: CGFloat = 16
    /// Long enough for macOS to lay the bar out and report where things are.
    static let settle = Duration.milliseconds(600)
    /// Each spacer leaves a small gap in the bar, so there are only ever a few.
    static let maxSpacers = 2

    /// The longest an item can be and still be laid out on every screen.
    static func collapsedLength(for screens: [Screen]) -> CGFloat {
        let narrowest = screens.map(\.width).min() ?? 1280
        return max(0, (narrowest / 2).rounded(.down) - itemPadding - 2)
    }

    /// Spacers needed beside the separator to fill the roomiest screen.
    static func spacerCount(for screens: [Screen]) -> Int {
        let room = screens.map(\.iconRoom).max() ?? 0
        let item = collapsedLength(for: screens) + itemPadding
        guard item > 0 else { return 0 }
        return min(maxSpacers, max(0, Int((room / item).rounded(.up)) - 1))
    }

    /// The items' indices from left to right. macOS doesn't always place new
    /// items in the order they were made, so each one's job follows from where
    /// it landed. Nil while any is unplaced or hidden, when positions are stale.
    static func leftToRight(_ positions: [CGFloat?]) -> [Int]? {
        let known = positions.compactMap(\.self)
        guard known.count == positions.count, Set(known).count == known.count else { return nil }
        return known.indices.sorted { known[$0] < known[$1] }
    }

    /// Clove's items stand shoulder to shoulder, or an icon between the line
    /// and the arrow stays in view when everything left of the arrow should go.
    /// Returns the one to pull up against its neighbour, nearest the arrow first.
    static func stray(_ frames: [CGRect]) -> Int? {
        frames.indices.dropLast().last { frames[$0 + 1].minX - frames[$0].maxX > 6 }
    }

    /// Hiding is safe only with the separator left of the arrow. Positions are
    /// each item's left edge on screen; nil means macOS hasn't placed it yet.
    static func canCollapse(arrow: CGFloat?, separator: CGFloat?) -> Bool {
        guard let arrow, let separator else { return false }
        return separator < arrow
    }

    /// A spacer only helps between the separator and the arrow. Left of the
    /// separator it does nothing, and right of the arrow it would hide it.
    static func isUsable(spacer: CGFloat?, arrow: CGFloat, separator: CGFloat) -> Bool {
        guard let spacer else { return false }
        return spacer > separator && spacer < arrow
    }

    // MARK: - Showing

    /// How long after the pointer leaves the icons tuck away again. Long
    /// enough to come back for a second one.
    static let linger = Duration.seconds(2)
    /// Room left for the notch, and what Clove shows beside it.
    static let notchMargin: CGFloat = 60

    /// The empty bar left of the arrow on one screen, or nil with too little to
    /// aim for. Icons sit the same distance from the right on every screen.
    /// App menus can run past the middle, so without a notch it starts later.
    static func peekZone(screen: CGRect, barHeight: CGFloat, notchRight: CGFloat?, arrowFromRight: CGFloat) -> CGRect? {
        let left = notchRight.map { $0 + notchMargin } ?? (screen.minX + screen.width * 0.6).rounded()
        let right = screen.maxX - arrowFromRight
        guard right - left >= 24 else { return nil }
        // One point over the top: a pointer pushed to the edge sits exactly on it.
        return CGRect(x: left, y: screen.maxY - barHeight, width: right - left, height: barHeight + 1)
    }

    /// A menu or panel dropped from the bar: above normal windows, starting
    /// just under it, and not something covering the whole screen.
    static func hangs(_ window: CGRect, layer: Int, screen: CGRect, barHeight: CGFloat) -> Bool {
        guard layer > 0, layer < 1000, window.height > 60, window.width < screen.width * 0.6 else { return false }
        let gap = window.minY - (screen.minY + barHeight)
        return window.intersects(screen) && gap > -10 && gap < 40
    }
}
