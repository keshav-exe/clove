import AppKit
import SwiftUI

/// The clear sheet over the screen that the picker and its glass panes are
/// drawn on. Clicks go straight through, and it's gone once you let go.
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
        guard !(model.isShown && model.session === session) else { return }
        let window = window ?? makeWindow()
        let flip = NSScreen.screens.first?.frame.maxY ?? 0
        let area = session.area
        window.setFrame(CGRect(x: area.minX, y: flip - area.maxY, width: area.width, height: area.height), display: false)
        model.session = session
        model.canPutBack = canPutBack
        window.orderFrontRegardless()
        // On the next turn, so the panes start from where your window is.
        DispatchQueue.main.async { [model] in model.isShown = true }
    }

    func hide() {
        guard window?.isVisible == true else { return }
        model.isShown = false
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
        let host = NSHostingView(rootView: SnapStageView(model: model))
        host.safeAreaRegions = []
        host.sizingOptions = []
        panel.contentView = host
        window = panel
        return panel
    }
}

struct SnapStageView: View {
    let model: SnapStage.Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let session = model.session {
                panes(session)
                SnapPicker(session: session, canPutBack: model.canPutBack)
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
        return ZStack(alignment: .topLeading) {
            Color.clear
            // By place, not by window: the pane stays put and what's in it changes.
            ForEach(Array(ghosts.enumerated()), id: \.offset) { _, ghost in
                let rect = model.isShown ? ghost.frame : ghost.frame.insetBy(dx: ghost.frame.width * 0.04, dy: ghost.frame.height * 0.04)
                SnapPane(isAnchor: ghost.isAnchor)
                    .frame(width: max(0, rect.width - 12), height: max(0, rect.height - 12))
                    .offset(x: rect.minX - session.area.minX + 6, y: rect.minY - session.area.minY + 6)
                    .transition(.opacity)
            }
        }
        .opacity(model.isShown ? 1 : 0)
        .animation(liquid, value: ghosts.map(\.frame))
    }
}

/// Where a window will land. Yours stays clear, since it's already there.
private struct SnapPane: View {
    let isAnchor: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if isAnchor {
            // Clear glass: only its edge shows, so your window stays readable.
            Color.clear.glassEffect(.clear, in: shape)
        } else {
            LiquidGlass(shape: shape, tint: 0)
        }
    }
}

/// The list in the middle: every window, by name.
struct SnapPicker: View {
    let session: SnapSession
    let canPutBack: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let rowHeight: CGFloat = 44
    static let maxRows = 8

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(.white.opacity(0.12))
                    .frame(height: Self.rowHeight)
                    .offset(y: CGFloat(session.selection - firstRow) * Self.rowHeight)
                    .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.82), value: session.selection)
                VStack(spacing: 0) {
                    ForEach(firstRow..<min(firstRow + Self.maxRows, session.choices), id: \.self) { index in
                        row(index)
                    }
                }
            }
            .padding(10)
            footer
        }
        .frame(width: 360)
        .liquidGlass(radius: 24, tint: 0.5)
        .shadow(color: .black.opacity(0.45), radius: 30, y: 14)
    }

    /// Long lists scroll a row at a time, keeping the next window in sight.
    private var firstRow: Int {
        min(max(0, session.selection - Self.maxRows + 2), max(0, session.choices - Self.maxRows))
    }

    @ViewBuilder
    private func row(_ index: Int) -> some View {
        let isPicked = index == session.selection
        HStack(spacing: 12) {
            if session.candidates.indices.contains(index) {
                let window = session.candidates[index]
                let app = NSRunningApplication(processIdentifier: window.pid)
                let name = app?.localizedName ?? ""
                Image(nsImage: app?.icon ?? NSImage())
                    .resizable()
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(window.title.isEmpty ? name : window.title)
                        .font(.system(size: 13, weight: .medium))
                    if !window.title.isEmpty, window.title != name {
                        Text(name).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if window.isMinimized {
                    Image(systemName: "dock.arrow.down.rectangle")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Minimized")
                }
            } else {
                Image(systemName: "rectangle.3.group")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 28, height: 28)
                Text("All \(session.tileable.count) windows")
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 8)
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .foregroundStyle(isPicked ? .primary : .secondary)
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            hint(["↑", "↓"], "macwindow.on.rectangle", "Window")
            Spacer(minLength: 0)
            hint(["←", "→"], "rectangle.lefthalf.inset.filled.arrow.left", "Side")
            if canPutBack {
                Spacer(minLength: 0)
                hint(["Z"], "arrow.uturn.backward", "Put back")
            }
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 18)
        .frame(height: 36)
        .background(.white.opacity(0.05))
    }

    /// The keys, then a picture of what they change.
    private func hint(_ keys: [String], _ symbol: String, _ action: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .frame(width: 20, height: 20)
                    .background(.white.opacity(0.1), in: .rect(cornerRadius: 5, style: .continuous))
            }
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .padding(.leading, 3)
        }
        .accessibilityElement()
        .accessibilityLabel("\(keys.joined(separator: " ")), \(action)")
    }
}
