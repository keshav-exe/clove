import AppKit
import SwiftUI

/// Clove's icon in a tray, and the one thing to do with it.
struct PermissionCard: View {
    let model: PermissionGuide.Model
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 388, height: 96)
    /// Room around the card for its shadow.
    static let margin: CGFloat = 40
    static let canvas = CGSize(width: size.width + margin * 2, height: size.height + margin * 2)

    var body: some View {
        HStack(spacing: 16) {
            tray
            VStack(alignment: .leading, spacing: 3) {
                title
                    .font(.system(size: 15, weight: .semibold))
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .contentTransition(.opacity)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: Self.size.width, height: Self.size.height)
        .overlay(alignment: .topTrailing) {
            if model.phase != .done { closeButton }
        }
        .liquidGlass(radius: 28, tint: 0.5)
        .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
        .scaleEffect(model.isShown || reduceMotion ? 1 : 0.92)
        .opacity(model.isShown ? 1 : 0)
        .frame(width: Self.canvas.width, height: Self.canvas.height)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.82), value: model.isShown)
        .animation(.easeOut(duration: 0.2), value: model.phase)
        .environment(\.colorScheme, .dark)
    }

    private var title: Text {
        switch model.phase {
        case .ready, .dragging:
            if MacPermission.listsTakeDrops {
                Text("Drag Clove into the list")
            } else if model.permission == .accessibility {
                Text("Click \(Image(systemName: "plus")) and choose Clove")
            } else {
                Text("Click \(Image(systemName: "plus")) and drag Clove in")
            }
        case .dropped: Text("Almost there")
        case .done: Text("\(model.permission.title) is on")
        }
    }

    private var detail: String {
        switch model.phase {
        case .ready:
            MacPermission.listsTakeDrops || model.permission == .fullDisk
                ? "Already in there? Just switch it on."
                : "Or Choose App… and drag this in."
        case .dragging: MacPermission.listsTakeDrops ? "Let go over the list" : "Let go over the window for choosing an app"
        case .dropped:
            if model.permission == .fullDisk { "Let macOS quit and reopen Clove" }
            else if MacPermission.listsTakeDrops { "Make sure Clove’s switch is on" }
            else { "Click Open, then allow it" }
        case .done: "You’re all set"
        }
    }

    /// The icon lifts out of its tray now and then, the way it will in your hand.
    private var tray: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.white.opacity(0.08))
            if model.phase == .done {
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Palette.Vivid.green)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                icon.opacity(model.phase == .dragging ? 0.25 : 1)
                DragHandle(model: model)
                    .accessibilityLabel("Clove")
                    .accessibilityHint("Drag into System Settings, or add Clove there with the plus button")
            }
        }
        .frame(width: 72, height: 72)
    }

    @ViewBuilder
    private var icon: some View {
        let image = Image(nsImage: DragHandle.icon)
            .resizable()
            .frame(width: 56, height: 56)
        if reduceMotion || model.phase != .ready {
            image
        } else {
            image.keyframeAnimator(initialValue: 0.0, repeating: true) { view, lift in
                view
                    .scaleEffect(1 + lift * 0.05)
                    .shadow(color: .black.opacity(lift * 0.5), radius: lift * 7, y: lift * 7)
                    .offset(y: lift * -9)
            } keyframes: { _ in
                LinearKeyframe(0, duration: 1.3)
                SpringKeyframe(1, duration: 0.5, spring: .smooth)
                SpringKeyframe(0, duration: 0.5, spring: .smooth)
            }
        }
    }

    private var closeButton: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(width: 20, height: 20)
                .background(.white.opacity(0.1), in: .circle)
                .padding(10)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

/// Hands macOS the app itself, exactly as if it came from Finder.
private struct DragHandle: NSViewRepresentable {
    let model: PermissionGuide.Model

    static var icon: NSImage { NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath) }

    func makeNSView(context: Context) -> Handle { Handle(model: model) }
    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView, NSDraggingSource {
        private let model: PermissionGuide.Model
        private var isDragging = false

        init(model: PermissionGuide.Model) {
            self.model = model
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            guard !isDragging else { return }
            isDragging = true
            let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
            let side: CGFloat = 56
            item.setDraggingFrame(CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side), contents: DragHandle.icon)
            beginDraggingSession(with: [item], event: event, source: self)
            model.phase = .dragging
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            context == .outsideApplication ? [.copy, .link, .generic] : []
        }

        func draggingSession(_ session: NSDraggingSession, endedAt point: NSPoint, operation: NSDragOperation) {
            isDragging = false
            if model.phase == .dragging { model.phase = operation.isEmpty ? .ready : .dropped }
        }
    }
}
