import SwiftUI

/// The island's outline: flush with the top of the screen, flaring out into
/// the menu bar at the top corners the way the hardware notch does, and
/// rounded at the bottom. Both radii animate, so the island can grow from a
/// tight notch into a soft panel in one spring.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    /// The floating island: a rounded rectangle, no shoulders.
    var isFloating = false
    /// How much of its rect to draw, hung from the top centre; nil for all of
    /// it. The island grows by animating this inside a canvas that never
    /// changes, so every layer drawn with it is the same outline on every
    /// frame, and nothing is laid out again on the way.
    var hanging: CGSize?

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(topRadius, bottomRadius), AnimatablePair(hanging?.width ?? 0, hanging?.height ?? 0)) }
        set {
            topRadius = newValue.first.first
            bottomRadius = newValue.first.second
            if hanging != nil { hanging = CGSize(width: newValue.second.first, height: newValue.second.second) }
        }
    }

    func path(in bounds: CGRect) -> Path {
        let rect = hanging.map { CGRect(x: bounds.midX - $0.width / 2, y: bounds.minY, width: max($0.width, 0), height: max($0.height, 0)) } ?? bounds
        if isFloating {
            return RoundedRectangle(cornerRadius: min(bottomRadius, rect.height / 2, rect.width / 2), style: .continuous).path(in: rect)
        }
        let top = min(topRadius, rect.width / 4)
        let bottom = min(bottomRadius, (rect.width - top * 2) / 2, rect.height - top)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // The left shoulder curves inward, so the island looks poured from the menu bar.
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top, y: rect.minY + top),
            control: CGPoint(x: rect.minX + top, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
            control: CGPoint(x: rect.minX + top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
            control: CGPoint(x: rect.maxX - top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - top, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}
