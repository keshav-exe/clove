import AppKit
import SwiftUI

struct TrendSeries: Equatable {
    let label: String
    let values: [Double]
    let color: Color
}

/// A live chart: smooth lines over a flat fill on a labelled grid. Resting on
/// it reads out any moment. New readings slide in from the right.
struct TrendChart: View {
    let series: [TrendSeries]
    /// The top of the scale. Nil fits the readings, rounded up to a clean number.
    var ceiling: Double?
    /// Readings across the full width, and the seconds between them.
    var capacity = CareHealthSnapshot.historyCapacity
    var interval = 2.0
    var height = 96.0
    let format: (Double) -> String
    @State private var pointer: Double?
    @State private var width = 0.0

    var body: some View {
        let top = ceiling ?? Self.niceCeiling(series.flatMap(\.values).max() ?? 0)
        VStack(spacing: 5) {
            HStack(alignment: .top, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    VStack(spacing: 0) {
                        ForEach(0..<5) { line in
                            if line > 0 { Spacer(minLength: 0) }
                            Rectangle().fill(Palette.ring.opacity(line == 4 ? 1 : 0.6)).frame(height: 1)
                        }
                    }
                    ForEach(series, id: \.label) { TrendLine(values: $0.values, color: $0.color, top: top, capacity: capacity) }
                    if let index = hoveredIndex { readout(index, top: top) }
                }
                .contentShape(.rect)
                .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
                .onContinuousHover { phase in
                    if case .active(let point) = phase { pointer = point.x } else { pointer = nil }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(format(top))
                    Spacer(minLength: 0)
                    Text(format(top / 2))
                    Spacer(minLength: 0)
                    Text("0")
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.vertical, -5)
            }
            .frame(height: height)
            HStack {
                Text(Self.ago(Double(capacity) * interval))
                Spacer()
                Text("Now")
            }
        }
        .prose(10)
        .monospacedDigit()
        .foregroundStyle(Palette.inkSecondary)
        .accessibilityElement()
        .accessibilityLabel(series.map(\.label).formatted(.list(type: .and)) + " over time")
        .accessibilityValue(series.compactMap { line in line.values.last.map { "\(line.label) \(format($0))" } }.joined(separator: ", "))
    }

    private var step: Double { width / Double(capacity - 1) }

    private var hoveredIndex: Int? {
        guard let pointer, step > 0, let count = series.first?.values.count, count > 0 else { return nil }
        let index = count - 1 - Int(((width - pointer) / step).rounded())
        return index >= 0 && index < count ? index : nil
    }

    private func readout(_ index: Int, top: Double) -> some View {
        let count = series.first?.values.count ?? 0
        let x = width - Double(count - 1 - index) * step
        let back = Double(count - 1 - index) * interval
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Palette.inkTertiary).frame(width: 1, height: height).offset(x: x - 0.5)
            ForEach(series, id: \.label) { line in
                if index < line.values.count {
                    Circle()
                        .fill(line.color)
                        .stroke(Palette.surface, lineWidth: 2)
                        .frame(width: 8, height: 8)
                        .offset(x: x - 4, y: TrendLine.y(line.values[index], top: top, height: height) - 4)
                }
            }
            HStack(spacing: 8) {
                Text(back < 1 ? "Now" : Self.ago(back)).foregroundStyle(Palette.inkSecondary)
                ForEach(series, id: \.label) { line in
                    if index < line.values.count {
                        HStack(spacing: 4) {
                            Circle().fill(line.color).frame(width: 6, height: 6)
                            Text(format(line.values[index])).foregroundStyle(Palette.ink)
                        }
                    }
                }
            }
            .prose(11, .medium)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Palette.surfaceMuted, in: .rect(cornerRadius: 6, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Palette.ring) }
            // Flips to the other side of the line past the middle, clear of the pointer.
            .alignmentGuide(.leading) { [width] in x > width / 2 ? $0.width + 8 - x : -8 - x }
        }
        .allowsHitTesting(false)
    }

    static func ago(_ seconds: Double) -> String {
        seconds >= 60 ? "\(Int((seconds / 60).rounded(.down)))m\(Int(seconds) % 60 == 0 ? "" : " \(Int(seconds) % 60)s") ago" : "\(Int(seconds))s ago"
    }

    /// 1, 2 or 5 times a power of ten, at or above the reading.
    static func niceCeiling(_ value: Double) -> Double {
        guard value > 0, value.isFinite else { return 1 }
        let power = pow(10, floor(log10(value)))
        return [1, 2, 5, 10].map { $0 * power }.first { $0 >= value } ?? value
    }
}

/// One line and the fill under it, on a fixed number of slots with the newest
/// at the right edge. Core Animation slides it, so nothing is drawn between readings.
struct TrendLine: View {
    let values: [Double]
    let color: Color
    let top: Double
    let capacity: Int
    var lineWidth = 1.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TrendLayers(values: values, color: color, top: top, capacity: capacity, lineWidth: lineWidth, slides: !reduceMotion)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    /// Kept a hair inside the plot, so a line at 0 or at the top isn't cut.
    static func y(_ value: Double, top: Double, height: Double) -> Double {
        1 + (1 - min(1, max(0, value / max(top, .leastNonzeroMagnitude)))) * (height - 2)
    }

    /// A smooth line through every reading that never passes them, so a peak is
    /// a peak: a monotone cubic, flat where the readings turn.
    static func path(_ values: [Double], top: Double, capacity: Int, size: CGSize) -> CGPath {
        let path = CGMutablePath()
        let step = size.width / Double(max(1, capacity - 1))
        let heights = values.suffix(capacity).map { y($0, top: top, height: size.height) }
        guard let first = heights.first else { return path }
        let rises = zip(heights, heights.dropFirst()).map { $1 - $0 }
        let slopes = heights.indices.map { index -> Double in
            guard index > 0, index < rises.count else { return rises.isEmpty ? 0 : rises[min(index, rises.count - 1)] }
            let before = rises[index - 1], after = rises[index]
            return before * after > 0 ? 2 * before * after / (before + after) : 0
        }
        let start = size.width - Double(heights.count - 1) * step
        path.move(to: CGPoint(x: start, y: first))
        for index in heights.indices.dropFirst() {
            let x = start + Double(index) * step
            path.addCurve(
                to: CGPoint(x: x, y: heights[index]),
                control1: CGPoint(x: x - step * 2 / 3, y: heights[index - 1] + slopes[index - 1] / 3),
                control2: CGPoint(x: x - step / 3, y: heights[index] - slopes[index] / 3)
            )
        }
        return path
    }
}

private struct TrendLayers: NSViewRepresentable {
    let values: [Double]
    let color: Color
    let top: Double
    let capacity: Int
    let lineWidth: Double
    let slides: Bool

    func makeNSView(context: Context) -> TrendLineView { TrendLineView() }

    func updateNSView(_ view: TrendLineView, context: Context) {
        let isNewReading = view.plot.map { !$0.values.isEmpty && $0.values != values } ?? false
        view.plot = self
        view.color = color.resolve(in: context.environment).cgColor
        view.draw()
        if isNewReading, slides { view.slide() }
    }
}

private final class TrendLineView: NSView {
    var plot: TrendLayers?
    var color = CGColor.clear
    private let line = CAShapeLayer()
    private let fill = CAShapeLayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        line.fillColor = nil
        line.lineJoin = .round
        line.lineCap = .round
        layer?.addSublayer(fill)
        layer?.addSublayer(line)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        draw()
    }

    func draw() {
        guard let plot, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let scale = window?.backingScaleFactor ?? 2
        for shape in [line, fill] { shape.contentsScale = scale }
        guard plot.values.count > 1 else {
            line.path = nil
            fill.path = nil
            return
        }
        let path = TrendLine.path(plot.values, top: plot.top, capacity: plot.capacity, size: bounds.size)
        line.path = path
        line.lineWidth = plot.lineWidth
        line.strokeColor = color
        let area = CGMutablePath()
        area.addPath(path)
        area.addLine(to: CGPoint(x: bounds.maxX, y: bounds.maxY))
        area.addLine(to: CGPoint(x: path.boundingBoxOfPath.minX, y: bounds.maxY))
        area.closeSubpath()
        fill.path = area
        fill.fillColor = color.copy(alpha: 0.14)
    }

    func slide() {
        guard let plot, plot.capacity > 1 else { return }
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = bounds.width / Double(plot.capacity - 1)
        slide.toValue = 0
        slide.duration = 0.5
        slide.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
        for shape in [line, fill] { shape.add(slide, forKey: "slide") }
    }
}
