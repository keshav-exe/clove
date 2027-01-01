import SwiftUI

/// The snap, acted out: your window makes room and the one behind it slides
/// in. Plays when the pane opens and again when you point at it.
struct SnapPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSnapped = false
    @State private var plays = 0

    private static let screen = CGSize(width: 264, height: 150)
    private static let gap: CGFloat = 7

    var body: some View {
        let size = Self.screen
        let half = CGSize(width: (size.width - Self.gap * 3) / 2, height: size.height - Self.gap * 2)
        let loose = CGSize(width: size.width * 0.58, height: size.height * 0.66)

        ZStack(alignment: .topLeading) {
            MiniWindow(isFront: false)
                .frame(width: isSnapped ? half.width : loose.width, height: isSnapped ? half.height : loose.height)
                .offset(x: isSnapped ? half.width + Self.gap * 2 : 88, y: isSnapped ? Self.gap : 34)
            MiniWindow(isFront: true)
                .frame(width: isSnapped ? half.width : loose.width, height: isSnapped ? half.height : loose.height)
                .offset(x: isSnapped ? Self.gap : 24, y: isSnapped ? Self.gap : 16)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 13, style: .continuous))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .contentShape(.rect)
        .onHover { if $0 { plays += 1 } }
        .task(id: plays) { await play() }
        .accessibilityElement()
        .accessibilityLabel("Two windows snapping side by side")
    }

    private func play() async {
        guard !reduceMotion else {
            isSnapped = true
            return
        }
        withAnimation(.smooth(duration: 0.3)) { isSnapped = false }
        try? await Task.sleep(for: .milliseconds(550))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) { isSnapped = true }
    }
}

private struct MiniWindow: View {
    let isFront: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { _ in
                    Circle().fill(.primary.opacity(isFront ? 0.35 : 0.18)).frame(width: 5, height: 5)
                }
            }
            ForEach([0.7, 0.9, 0.5], id: \.self) { width in
                Capsule()
                    .fill(isFront ? AnyShapeStyle(Color.accentColor.opacity(0.45)) : AnyShapeStyle(.primary.opacity(0.14)))
                    .frame(height: 5)
                    .scaleEffect(x: width, anchor: .leading)
            }
            Spacer(minLength: 0)
        }
        .padding(9)
        .background(Palette.surface, in: shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.12), lineWidth: 1) }
    }
}
