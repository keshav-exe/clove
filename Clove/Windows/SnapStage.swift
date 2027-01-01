import AppKit
import SwiftUI

/// The clear sheet over the screen that the picker and its glass panes are
/// drawn on. Gone once you let go.
@MainActor
final class SnapStage {
    @MainActor
    @Observable
    final class Model {
        var session: SnapSession?
        var isShown = false
        var canPutBack = false
    }

    private let model = Model()
    private var window: NSPanel?
    private var hideTask: Task<Void, Never>?

    /// Made while the windows are being looked up, so the first show is instant.
    func prepare() {
        if window == nil { _ = makeWindow() }
    }

    func show(_ session: SnapSession, canPutBack: Bool) {
        hideTask?.cancel()
        let window = window ?? makeWindow()
        let flip = NSScreen.screens.first?.frame.maxY ?? 0
        let area = session.area
        let frame = CGRect(x: area.minX, y: flip - area.maxY, width: area.width, height: area.height)
        // Again only for another screen; the picker keeps itself up to date.
        if window.frame != frame { window.setFrame(frame, display: false) }
        guard !(model.isShown && model.session === session) else { return }
        model.session = session
        model.canPutBack = canPutBack
        window.ignoresMouseEvents = false
        window.orderFrontRegardless()
        // On the next turn, so the panes start from where your window is.
        DispatchQueue.main.async { [model] in model.isShown = true }
    }

    func hide() {
        guard window?.isVisible == true else { return }
        model.isShown = false
        // Fading out, it's already out of the way.
        window?.ignoresMouseEvents = true
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard let self, !Task.isCancelled else { return }
            window?.orderOut(nil)
            model.session = nil
        }
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: .darkAqua)
        let host = ClickThroughHost(rootView: SnapStageView(model: model))
        host.safeAreaRegions = []
        host.sizingOptions = []
        panel.contentView = host
        window = panel
        return panel
    }
}

/// Takes the first click, though its window never becomes the active one.
private final class ClickThroughHost<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct SnapStageView: View {
    let model: SnapStage.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// So the labels can stay out from under it.
    @State private var pickerSize = CGSize(width: 400, height: 380)

    var body: some View {
        ZStack {
            if let session = model.session {
                panes(session)
                SnapPicker(session: session, canPutBack: model.canPutBack)
                    .onGeometryChange(for: CGSize.self, of: \.size) { pickerSize = $0 }
                    .scaleEffect(model.isShown || reduceMotion ? 1 : 0.9)
                    .opacity(model.isShown ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(liquid, value: model.isShown)
        .environment(\.colorScheme, .dark)
    }

    /// Quick, with just enough give to feel like liquid finding its level.
    private var liquid: Animation? {
        reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.8)
    }

    private func panes(_ session: SnapSession) -> some View {
        let ghosts = session.ghosts
        // With two there's no mistaking which one you're choosing.
        let picked = ghosts.count > 2 && session.arrangement != .everything ? session.picked?.id : nil
        let covered = CGRect(
            x: (session.area.width - pickerSize.width) / 2, y: (session.area.height - pickerSize.height) / 2,
            width: pickerSize.width, height: pickerSize.height
        )
        return ZStack(alignment: .topLeading) {
            Color.clear
            // By place, not by window: the pane stays put and what's in it changes.
            ForEach(Array(ghosts.enumerated()), id: \.offset) { _, ghost in
                let full = ghost.frame.offsetBy(dx: -session.area.minX, dy: -session.area.minY)
                let rect = model.isShown ? full : full.insetBy(dx: full.width * 0.04, dy: full.height * 0.04)
                let label = SnapPane.labelCentre(in: full, avoiding: covered)
                SnapPane(ghost: ghost, isPicked: ghost.id == picked, label: CGPoint(x: label.x - full.midX, y: label.y - full.midY))
                    .frame(width: max(0, rect.width - 12), height: max(0, rect.height - 12))
                    .offset(x: rect.minX + 6, y: rect.minY + 6)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .opacity(model.isShown ? 1 : 0)
        .animation(liquid, value: ghosts.map(\.frame))
        .animation(liquid, value: pickerSize)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: ghosts.map(\.id))
    }
}

/// Where a window will land, saying which one. Yours is clear glass and the
/// others dark, so you can tell them apart; the one you're choosing is lighter.
struct SnapPane: View {
    let ghost: SnapSession.Ghost
    let isPicked: Bool
    /// How far the label sits from the middle.
    let label: CGPoint

    static let labelSize = CGSize(width: 220, height: 132)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            if ghost.isAnchor {
                Color.clear.glassEffect(.clear, in: shape)
                shape.fill(.white.opacity(0.08))
            } else {
                LiquidGlass(shape: shape, tint: 0)
                shape.fill(.white.opacity(isPicked ? 0.12 : 0))
            }
            name
                .id(ghost.id)
                .transition(.opacity)
                .offset(x: label.x, y: label.y)
        }
    }

    private var name: some View {
        let app = NSRunningApplication(processIdentifier: ghost.pid)
        let appName = app?.localizedName ?? ""
        return VStack(spacing: 2) {
            Image(nsImage: app?.icon ?? NSImage())
                .resizable()
                .frame(width: 64, height: 64)
                .padding(.bottom, 4)
            Text(appName)
                .font(.system(size: 15, weight: .semibold))
            if !ghost.title.isEmpty, ghost.title != appName {
                Text(ghost.title)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background {
            // Your own window shows through its pane, so the label brings its own dark.
            if ghost.isAnchor {
                LiquidGlass(shape: RoundedRectangle(cornerRadius: 20, style: .continuous), tint: 0.4)
            }
        }
        .frame(maxWidth: Self.labelSize.width)
    }

    /// The middle of the pane, or of the biggest part of it the picker leaves free.
    static func labelCentre(in pane: CGRect, avoiding picker: CGRect) -> CGPoint {
        let middle = CGPoint(x: pane.midX, y: pane.midY)
        let atRest = CGRect(x: middle.x - labelSize.width / 2, y: middle.y - labelSize.height / 2, width: labelSize.width, height: labelSize.height)
        guard atRest.intersects(picker) else { return middle }
        let free = [
            CGRect(x: pane.minX, y: pane.minY, width: pane.width, height: picker.minY - pane.minY),
            CGRect(x: pane.minX, y: picker.maxY, width: pane.width, height: pane.maxY - picker.maxY),
            CGRect(x: pane.minX, y: pane.minY, width: picker.minX - pane.minX, height: pane.height),
            CGRect(x: picker.maxX, y: pane.minY, width: pane.maxX - picker.maxX, height: pane.height),
        ]
        // How much of the label fits comes first, then how much room is left over.
        func fit(_ part: CGRect) -> CGFloat {
            min(1, max(0, part.size.width) / labelSize.width) * min(1, max(0, part.size.height) / labelSize.height)
        }
        let best = free.max { a, b in
            let (first, second) = (fit(a), fit(b))
            return first == second ? a.width * a.height < b.width * b.height : first < second
        }
        return best.map { CGPoint(x: $0.midX, y: $0.midY) } ?? middle
    }
}
