import AppKit
import SwiftUI

/// How much is scrolled out of sight past each end, from 0 (nothing) to 1.
struct SoftEdges: Equatable {
    var top: CGFloat = 0
    var bottom: CGFloat = 0

    init() {}

    /// `above` and `below` are points of content hidden past each end.
    init(above: CGFloat, below: CGFloat) {
        top = min(max(above / 20, 0), 1)
        bottom = min(max(below / 20, 0), 1)
    }
}

extension View {
    /// Content blurs more and more, and fades, as it scrolls out past the top
    /// or bottom, instead of being sliced off. macOS's own soft scroll edge
    /// draws a hard line on see-through glass. At rest nothing is drawn.
    func softScrollEdges() -> some View {
        modifier(SoftScrollEdges())
    }

    /// The same, for a list that reports its own scrolling.
    func softEdges(_ edges: SoftEdges) -> some View {
        overlay(alignment: .top) { EdgeBlur(edge: .top, strength: edges.top) }
            .overlay(alignment: .bottom) { EdgeBlur(edge: .bottom, strength: edges.bottom) }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(1 - edges.top), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: EdgeBlur.height * 0.8)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(1 - edges.bottom)], startPoint: .top, endPoint: .bottom)
                        .frame(height: EdgeBlur.height * 0.8)
                }
            }
    }
}

private struct SoftScrollEdges: ViewModifier {
    @State private var edges = SoftEdges()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: SoftEdges.self) { scroll in
                let above = scroll.contentOffset.y + scroll.contentInsets.top
                let length = scroll.contentSize.height + scroll.contentInsets.top + scroll.contentInsets.bottom
                return SoftEdges(above: above, below: length - scroll.containerSize.height - above)
            } action: { _, new in
                edges = new
            }
            .softEdges(edges)
    }
}

private struct EdgeBlur: View {
    static let height: CGFloat = 40

    let edge: VerticalEdge
    let strength: CGFloat

    var body: some View {
        if strength > 0 {
            VariableBlur(edge: edge)
                .frame(height: Self.height)
                .opacity(strength)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Blurs what's behind it in the window, strongest at `edge` and clearing
/// away from it. Core Animation does this but doesn't offer it publicly, so if
/// a macOS ever drops it there's no blur, and the fade does the job alone.
private struct VariableBlur: NSViewRepresentable {
    let edge: VerticalEdge

    func makeNSView(context: Context) -> NSView { BlurView(edge: edge) }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class BlurView: NSView {
        init(edge: VerticalEdge) {
            super.init(frame: .zero)
            wantsLayer = true
            if let filter = Self.filter(edge) { layer?.filters = [filter] }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func makeBackingLayer() -> CALayer {
            (NSClassFromString("CABackdropLayer") as? CALayer.Type)?.init() ?? CALayer()
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private static func filter(_ edge: VerticalEdge) -> NSObject? {
            let make = NSSelectorFromString("filterWithType:")
            guard let type = NSClassFromString("CAFilter") as? NSObject.Type, type.responds(to: make),
                  let filter = type.perform(make, with: "variableBlur")?.takeUnretainedValue() as? NSObject,
                  let mask = mask(edge) else { return nil }
            filter.setValue(6, forKey: "inputRadius")
            filter.setValue(mask, forKey: "inputMaskImage")
            filter.setValue(true, forKey: "inputNormalizeEdges")
            return filter
        }

        /// How much to blur, as opacity: full at the edge, easing to none.
        private static func mask(_ edge: VerticalEdge) -> CGImage? {
            let height = 64
            guard let context = CGContext(
                data: nil, width: 4, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return nil }
            for y in 0..<height {
                // Drawn from the bottom up.
                let up = CGFloat(y) / CGFloat(height - 1)
                let amount = edge == .top ? up : 1 - up
                context.setFillColor(CGColor(gray: 0, alpha: amount * amount))
                context.fill(CGRect(x: 0, y: y, width: 4, height: 1))
            }
            return context.makeImage()
        }
    }
}
