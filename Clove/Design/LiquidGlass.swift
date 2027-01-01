import SwiftUI

/// Thick black glass, for everything that floats over other apps: the island,
/// the search bar, the panel and the window picker. Dark enough to read on a
/// white page, clear enough to see what's moving behind it. The edge is
/// macOS's own: the black thins towards the rim, so the glass there bends
/// what's behind it, and no border is drawn.
///
/// It's drawn once and holds still, so it costs nothing while it's up.
struct LiquidGlass<Outline: Shape>: View {
    let shape: Outline
    /// 0 is clear, 1 is tinted: the same way round as the system's slider.
    var tint: Double = 0.25
    /// Where the pane starts and ends in its own frame, for an outline that
    /// fills only part of it.
    var height: CGFloat?
    /// The camera housing, at the top centre. Only it is black; the black
    /// melts into the glass around it.
    var camera: CGSize?

    var body: some View {
        GeometryReader { proxy in
            let full = max(proxy.size.height, 1)
            let end = UnitPoint(x: 0.5, y: min(1, (height ?? full) / full))
            ZStack {
                Color.clear.glassEffect(.regular, in: shape)
                shape.fill(LinearGradient(
                    colors: [.black.opacity(0.66 + tint * 0.28), .black.opacity(0.54 + tint * 0.34)],
                    startPoint: .top, endPoint: end
                ))
                .mask { body(of: shape) }
                if let camera {
                    housing(camera).clipShape(shape)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func housing(_ camera: CGSize) -> some View {
        ZStack(alignment: .top) {
            // Three ever wider, ever fainter pools, so there's no edge to see.
            pool(camera, spread: 74, blur: 34, opacity: 0.35)
            pool(camera, spread: 34, blur: 18, opacity: 0.7)
            pool(camera, spread: 8, blur: 6, opacity: 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func pool(_ camera: CGSize, spread: CGFloat, blur: CGFloat, opacity: Double) -> some View {
        // Starts above the screen, so the blur never thins it at the top.
        RoundedRectangle(cornerRadius: 12 + spread / 2, style: .continuous)
            .fill(.black.opacity(opacity))
            .frame(width: camera.width + spread, height: camera.height * 2 + spread / 2)
            .blur(radius: blur)
            .offset(y: -camera.height)
    }

    /// Everything but the rim, which clears in two soft steps: a wide one for
    /// the thickness, a tight one where light bends the most.
    private func body(of shape: Outline) -> some View {
        ZStack {
            shape.fill(.black)
            shape.stroke(.black.opacity(0.45), lineWidth: 16)
                .blur(radius: 7)
                .blendMode(.destinationOut)
            shape.stroke(.black.opacity(0.5), lineWidth: 4)
                .blur(radius: 1.5)
                .blendMode(.destinationOut)
        }
        .compositingGroup()
    }
}

extension View {
    /// Puts a view on a pane of Clove's black glass, dark in either theme.
    func liquidGlass(radius: CGFloat, tint: Double = 0.25) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background { LiquidGlass(shape: shape, tint: tint) }
            .clipShape(shape)
            .environment(\.colorScheme, .dark)
    }
}
