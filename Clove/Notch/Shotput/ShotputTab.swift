import SwiftUI
import UniformTypeIdentifiers

/// A drag on its way to Shotput's tab, and how it went.
enum ShotputDrop: Equatable {
    /// Close enough that the island opened onto the well.
    case near(ShotputBridge.Payload)
    /// Over the island: letting go pins it.
    case targeted(ShotputBridge.Payload)
    case pinned(Int)
    case alreadyPinned
    case failed

    var payload: ShotputBridge.Payload? {
        switch self {
        case let .near(payload), let .targeted(payload): payload
        default: nil
        }
    }
}

/// Shotput's tab: a capture a click away, and the pins under it. Clicking a
/// pin opens it in Shotput, dragging takes it anywhere, and dragging files
/// onto the island pins them.
struct ShotputTab: View {
    @Environment(NotchModel.self) private var notch
    @Environment(\.closePanel) private var closePanel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let bridge = ShotputBridge.shared
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        let drop = notch.shotputDrop

        VStack(spacing: 10) {
            captureRow
            ZStack {
                if bridge.pins.isEmpty {
                    EmptyWell()
                } else {
                    LazyVGrid(columns: Self.columns, spacing: 8) {
                        ForEach(bridge.pins) { pin in
                            PinTile(pin: pin)
                                .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .opacity(drop == nil ? 1 : 0.25)
                    .blur(radius: drop == nil ? 0 : 6)
                }
                if let drop {
                    DropWell(drop: drop)
                        .transition(.opacity.animation(.easeOut(duration: 0.14)))
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.18), value: bridge.pins.map(\.id))
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.1), value: drop)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .onAppear {
            bridge.refreshInstall()
            bridge.reload()
        }
    }

    private var captureRow: some View {
        HStack(spacing: 6) {
            CaptureButton(title: "Area", symbol: "viewfinder") { capture(.area) }
            CaptureButton(title: "Window", symbol: "macwindow") { capture(.window) }
            CaptureButton(title: "Text", symbol: "text.viewfinder") { capture(.text) }
            Spacer(minLength: 8)
            if !bridge.pins.isEmpty {
                Text("\(bridge.pins.count) pinned")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .contentTransition(.numericText())
            }
        }
    }

    /// The island closes first, so the selection isn't drawn under it.
    private func capture(_ kind: ShotputBridge.Capture) {
        closePanel()
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            bridge.capture(kind)
        }
    }
}

// MARK: - Pieces

private struct CaptureButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(CaptureLabelStyle())
        }
        .buttonStyle(NotchPillButtonStyle(isProminent: false))
    }
}

private struct CaptureLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 10.5, weight: .semibold))
            configuration.title
        }
    }
}

/// One pin: its picture, or its kind and name. Hover for copy and remove.
private struct PinTile: View {
    let pin: ShotputPin
    @Environment(\.closePanel) private var closePanel
    @State private var isHovered = false
    @State private var copied = false

    private let bridge = ShotputBridge.shared
    private let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        Color.primary.opacity(0.06)
            .overlay {
                if let picture = bridge.picture(for: pin) {
                    Image(nsImage: picture)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    VStack(spacing: 3) {
                        Image(nsImage: bridge.icon(for: pin))
                            .resizable()
                            .frame(width: 28, height: 28)
                        Text(pin.title)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 6)
                    }
                }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 30)
                    .opacity(isHovered ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .aspectRatio(1.5, contentMode: .fit)
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color.white.opacity(isHovered ? 0.28 : 0.1), lineWidth: 1) }
            .overlay(alignment: .bottomLeading) {
                if isHovered {
                    // Screenshots are for marking up: the editor is one click, in plain sight.
                    EditPill(isImage: pin.isImage) {
                        closePanel()
                        bridge.open(pin)
                    }
                    .padding(5)
                    .transition(.opacity.combined(with: .offset(y: 4)).combined(with: .scale(scale: 0.9, anchor: .bottomLeading)))
                }
            }
            .overlay(alignment: .topTrailing) {
                if isHovered {
                    HStack(spacing: 3) {
                        TileButton(symbol: copied ? "checkmark" : "doc.on.doc", help: "Copy") {
                            bridge.copy(pin)
                            copied = true
                        }
                        TileButton(symbol: "xmark", help: "Remove") { bridge.remove(pin) }
                    }
                    .padding(4)
                    .transition(.opacity)
                }
            }
            .scaleEffect(isHovered ? 1.03 : 1)
            .contentShape(shape)
            .onHover { hovering in
                isHovered = hovering
                if !hovering { copied = false }
            }
            .animation(.spring(duration: 0.22, bounce: 0.2), value: isHovered)
            .onTapGesture {
                closePanel()
                bridge.open(pin)
            }
            .onDrag {
                NSItemProvider(contentsOf: bridge.url(for: pin)) ?? NSItemProvider()
            }
            .contextMenu {
                Button(pin.isImage ? "Edit in Shotput" : "Open") {
                    closePanel()
                    bridge.open(pin)
                }
                Button("Copy") { bridge.copy(pin) }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([bridge.url(for: pin)])
                }
                Divider()
                Button("Remove") { bridge.remove(pin) }
                Button("Remove All") { bridge.removeAll() }
            }
            .help(pin.title)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pin.title)
            .accessibilityAddTraits(.isButton)
    }
}

/// Opens the pin in Shotput's editor, or a file in its app.
private struct EditPill: View {
    let isImage: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: isImage ? "pencil.tip" : "arrow.up.forward")
                    .font(.system(size: 8.5, weight: .bold))
                Text(isImage ? "Edit" : "Open")
                    .font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(isHovered ? Palette.Vivid.cyan.opacity(0.9) : .black.opacity(0.62), in: .capsule)
            .overlay { Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5) }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(isImage ? "Edit in Shotput" : "Open")
    }
}

private struct TileButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(.black.opacity(0.62), in: .circle)
                .contentTransition(.symbolEffect(.replace))
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// Nothing pinned yet: where things go, and how they get there.
private struct EmptyWell: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "pin")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.tertiary)
            Text("Drag files onto the notch to pin them here.\nPinned captures show up too.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 118)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
    }
}

/// The well a drag lands in. It brightens when the drag is over the island.
private struct DropWell: View {
    let drop: ShotputDrop

    var body: some View {
        let targeted = if case .targeted = drop { true } else { false }
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace))
                .scaleEffect(targeted ? 1.12 : 1)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .contentTransition(.opacity)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: 118)
        .background(tint.opacity(targeted ? 0.14 : 0.06), in: shape)
        .overlay {
            shape.strokeBorder(tint.opacity(targeted ? 0.9 : 0.4), style: StrokeStyle(lineWidth: 1.5, dash: targeted ? [] : [5, 4]))
        }
    }

    private var symbol: String {
        switch drop {
        case .near, .targeted: "tray.and.arrow.down.fill"
        case .pinned: "checkmark"
        case .alreadyPinned: "pin.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch drop {
        case .near, .targeted: Palette.Vivid.cyan
        case .pinned: Palette.mint
        case .alreadyPinned: Palette.accent
        case .failed: Palette.Vivid.yellow
        }
    }

    private var title: String {
        switch drop {
        case let .near(payload), let .targeted(payload):
            if payload.capture != nil { return "Pin this capture" }
            if let name = payload.name { return "Pin \(name)" }
            return payload.count > 1 ? "Pin \(payload.count) items" : "Drop to pin"
        case let .pinned(count): return count == 1 ? "Pinned" : "Pinned \(count)"
        case .alreadyPinned: return "Already pinned"
        case .failed: return "Couldn't pin that"
        }
    }
}

/// Shotput's own icon, for its tab and its moments.
struct ShotputAppIcon: View {
    let size: CGFloat

    var body: some View {
        if let icon = ShotputBridge.shared.appIcon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: size * 0.75, weight: .semibold))
                .frame(width: size, height: size)
        }
    }
}
