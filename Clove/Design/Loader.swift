import AppKit
import SwiftUI

/// Clove's own mark, blooming one petal after another while it turns. Core
/// Animation runs it, so it stays smooth while the app is busy with the very
/// thing it's waiting for. With Reduce Motion the petals only fade.
struct Loader: View {
    var size: Double = 16
    var colors: [Color] = [Palette.inkSecondary]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LoaderLayers(size: size, colors: colors, moves: !reduceMotion)
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel("Loading")
    }
}

/// A whole page or panel on its way: a big mark over what it's doing.
struct LoadingState: View {
    let title: String

    var body: some View {
        VStack(spacing: 14) {
            Loader(size: 40, colors: [Palette.accent, Palette.mint])
            Text(title)
                .prose(13)
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Rows in the shape of the ones on their way, pulsing in a wave down the card.
struct SkeletonRows: View {
    var count = 5
    var rowHeight: Double = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        SkeletonLayers(count: count, rowHeight: rowHeight, animates: !reduceMotion)
            .frame(maxWidth: .infinity)
            .frame(height: Double(count) * rowHeight)
            .accessibilityElement()
            .accessibilityLabel("Loading")
    }
}

private struct LoaderLayers: NSViewRepresentable {
    let size: Double
    let colors: [Color]
    let moves: Bool

    func makeNSView(context: Context) -> LoaderView { LoaderView() }

    func updateNSView(_ view: LoaderView, context: Context) {
        view.show(size: size, colors: colors.map { $0.resolve(in: context.environment).cgColor }, moves: moves)
    }
}

private final class LoaderView: NSView {
    private struct Look: Equatable {
        let size: Double
        let colors: [CGColor]
        let moves: Bool
    }
    private var look: Look?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(size: Double, colors: [CGColor], moves: Bool) {
        let next = Look(size: size, colors: colors, moves: moves)
        guard next != look, !colors.isEmpty else { return }
        look = next
        wantsLayer = true

        // The app icon's proportions: four circles meeting around a small hole.
        let half = size / 2
        let radius = half * 0.56
        let reach = half * 0.42
        let flower = CALayer()
        flower.frame = CGRect(x: 0, y: 0, width: size, height: size)
        let hole = CAShapeLayer()
        let path = CGMutablePath()
        path.addRect(flower.bounds)
        path.addEllipse(in: flower.bounds.insetBy(dx: half * 0.8, dy: half * 0.8))
        hole.path = path
        hole.fillRule = .evenOdd
        flower.mask = hole

        for (index, corner) in [(-1.0, 1.0), (1, 1), (1, -1), (-1, -1)].enumerated() {
            let petal = CALayer()
            petal.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
            petal.position = CGPoint(x: half + corner.0 * reach, y: half + corner.1 * reach)
            petal.cornerRadius = radius
            petal.backgroundColor = colors[index % colors.count]
            let bloom = CAAnimationGroup()
            bloom.animations = [.keyframes("opacity", [0.25, 1, 0.25])] + (moves ? [.keyframes("transform.scale", [0.5, 1, 0.5])] : [])
            bloom.duration = 1.2
            bloom.repeatCount = .infinity
            bloom.timeOffset = 1.2 - Double(index) * 0.3
            bloom.isRemovedOnCompletion = false
            petal.add(bloom, forKey: "bloom")
            flower.addSublayer(petal)
        }
        if moves {
            // A quarter turn lands the flower on itself, so the loop has no seam.
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = -Double.pi / 2
            turn.duration = 2.4
            turn.repeatCount = .infinity
            turn.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            turn.isRemovedOnCompletion = false
            flower.add(turn, forKey: "turn")
        }
        layer?.sublayers = [flower]
    }
}

private struct SkeletonLayers: NSViewRepresentable {
    let count: Int
    let rowHeight: Double
    let animates: Bool

    func makeNSView(context: Context) -> SkeletonView { SkeletonView() }

    func updateNSView(_ view: SkeletonView, context: Context) {
        view.count = count
        view.rowHeight = rowHeight
        view.animates = animates
        view.color = Palette.track.resolve(in: context.environment).cgColor
        view.needsLayout = true
    }
}

private final class SkeletonView: NSView {
    var count = 0
    var rowHeight = 44.0
    var animates = true
    var color = CGColor.clear

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        wantsLayer = true
        layer?.sublayers = (0..<count).map { index in
            let row = CALayer()
            row.frame = CGRect(x: 0, y: Double(index) * rowHeight, width: bounds.width, height: rowHeight)
            let middle = rowHeight / 2
            let name = [0.34, 0.24, 0.42, 0.28, 0.37][index % 5]
            let bars = [
                CGRect(x: 16, y: middle - 11, width: 22, height: 22),
                CGRect(x: 50, y: middle - 10, width: bounds.width * name, height: 8),
                CGRect(x: 50, y: middle + 4, width: bounds.width * name * 0.6, height: 6),
                CGRect(x: bounds.width - 16 - 48, y: middle - 4, width: 48, height: 8),
            ]
            for frame in bars {
                let bar = CALayer()
                bar.frame = frame
                bar.cornerRadius = min(6, frame.height / 2)
                bar.backgroundColor = color
                row.addSublayer(bar)
            }
            if animates {
                let pulse = CAAnimation.keyframes("opacity", [1, 0.35, 1])
                pulse.duration = 1.5
                pulse.repeatCount = .infinity
                pulse.timeOffset = 1.5 - Double(index % 10) * 0.12
                pulse.isRemovedOnCompletion = false
                row.add(pulse, forKey: "pulse")
            }
            return row
        }
    }
}

private extension CAAnimation {
    static func keyframes(_ keyPath: String, _ values: [Double]) -> CAAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.timingFunctions = values.dropFirst().map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }
        return animation
    }
}
