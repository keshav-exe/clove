import AppKit
import SwiftUI

/// What you see while the shortcut's held: the layouts on top, then every
/// window by name. Keys or clicks, whichever is nearer.
struct SnapPicker: View {
    let session: SnapSession
    let canPutBack: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let rowHeight: CGFloat = 44
    static let maxRows = 6

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    step("[", by: -1, "Last layout")
                    arrangements
                    step("]", by: 1, "Next layout")
                }
                Text(session.arrangement.title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 8)
            VStack(spacing: 0) {
                row(session.anchor)
                if listsWindows { windows }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
            footer
        }
        .frame(width: 400)
        .liquidGlass(radius: 24, tint: 0.5)
        .shadow(color: .black.opacity(0.45), radius: 30, y: 14)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.86), value: listsWindows)
    }

    /// Some layouts leave nothing to pick.
    private var listsWindows: Bool {
        session.arrangement != .single && session.arrangement != .everything && !session.candidates.isEmpty
    }

    // MARK: - Layouts

    private var arrangements: some View {
        HStack(spacing: 4) {
            ForEach(session.offered, id: \.self) { arrangement in
                let isPicked = arrangement == session.arrangement
                LayoutGlyph(frames: glyph(arrangement), isBright: isPicked)
                    .frame(width: 40, height: 26)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(.white.opacity(isPicked ? 0.14 : 0), in: .rect(cornerRadius: 12, style: .continuous))
                    .contentShape(.rect)
                    .onTapGesture { session.use(arrangement) }
                    .accessibilityElement()
                    .accessibilityLabel(arrangement.title)
                    .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: session.arrangement)
    }

    /// The keys stand either side of the layouts they step through.
    private func step(_ key: String, by step: Int, _ label: String) -> some View {
        keycap(key)
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 26, height: 46)
            .contentShape(.rect)
            .onTapGesture { session.stepArrangement(by: step) }
            .accessibilityElement()
            .accessibilityLabel("\(label), \(key)")
            .accessibilityAddTraits(.isButton)
    }

    /// The picked one shows what it's really doing, side and size included.
    private func glyph(_ arrangement: SnapArrangement) -> [CGRect] {
        if arrangement == session.arrangement {
            return session.ghosts.map { SavedArrangement.fraction($0.frame, of: session.area) }
        }
        if arrangement == .single { return [CGRect(x: 0, y: 0, width: 1, height: 1)] }
        let count = arrangement == .everything ? 5 : arrangement.places(of: .max) ?? 1
        let node = arrangement.node(count: count, share: arrangement.share, isWide: session.area.width >= session.area.height)
        let frames = SnapLayout.solve(node, in: CGRect(x: 0, y: 0, width: 1000, height: 1000))
        return (0..<count).compactMap { frames[$0].map { CGRect(x: $0.minX / 1000, y: $0.minY / 1000, width: $0.width / 1000, height: $0.height / 1000) } }
    }

    // MARK: - Windows

    private var windows: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(.white.opacity(0.12))
                .frame(height: Self.rowHeight)
                .offset(y: CGFloat(session.selection - firstRow) * Self.rowHeight)
                .animation(reduceMotion ? nil : .spring(response: 0.18, dampingFraction: 0.82), value: session.selection)
            VStack(spacing: 0) {
                ForEach(session.candidates[firstRow..<min(firstRow + Self.maxRows, session.candidates.count)]) { window in
                    row(window)
                        .contentShape(.rect)
                        .onTapGesture { session.pick(window.id) }
                }
            }
        }
    }

    /// Long lists scroll a row at a time, keeping the next window in sight.
    private var firstRow: Int {
        min(max(0, session.selection - Self.maxRows + 2), max(0, session.candidates.count - Self.maxRows))
    }

    private func row(_ window: DesktopWindow) -> some View {
        let app = NSRunningApplication(processIdentifier: window.pid)
        let name = app?.localizedName ?? ""
        let isPicked = window.id == session.picked?.id
        let isMine = window.id == session.anchor.id
        // Where it goes, if it's coming along.
        let ghosts = session.ghosts
        let place = ghosts.firstIndex { $0.id == window.id }
        return HStack(spacing: 12) {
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
            if isMine {
                Text("This window")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            if let place {
                LayoutGlyph(frames: ghosts.map { SavedArrangement.fraction($0.frame, of: session.area) }, marked: place)
                    .frame(width: 32, height: 21)
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
        .foregroundStyle(place != nil ? .primary : .secondary)
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityValue(place == nil ? "" : "Included")
        .accessibilityAddTraits(isMine ? [] : isPicked ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Keys

    private var footer: some View {
        HStack(spacing: 0) {
            if session.arrangement == .single {
                hint(["←", "→", "↑", "↓"], "rectangle.inset.topleft.filled", "Edges and corners")
            } else if session.arrangement != .everything {
                hint(["←", "→"], "arrow.left.arrow.right", "Other side")
            }
            if session.arrangement != .everything {
                Spacer(minLength: 0)
                hint(["−", "+"], "arrow.up.left.and.arrow.down.right", "Size")
            }
            if session.areas.count > 1 {
                Spacer(minLength: 0)
                hint(["D"], "display.2", "Next display")
            }
            if canPutBack {
                Spacer(minLength: 0)
                hint(["Z"], "arrow.uturn.backward", "Put back")
            }
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.horizontal, 16)
        .frame(height: 42)
        .background(.white.opacity(0.05))
    }

    private func keycap(_ key: String) -> some View {
        Text(key)
            .padding(.horizontal, key.count > 1 ? 6 : 0)
            .frame(minWidth: 18, minHeight: 20)
            .background(.white.opacity(0.1), in: .rect(cornerRadius: 5, style: .continuous))
    }

    /// The keys, then a picture of what they change.
    private func hint(_ keys: [String], _ symbol: String, _ action: String) -> some View {
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { key in
                keycap(key)
            }
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.leading, 3)
        }
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("\(keys.joined(separator: " ")), \(action)")
    }
}

/// A layout in miniature, with one of its places lit: the first, where your
/// window goes, unless told otherwise.
struct LayoutGlyph: View {
    /// In fractions of the screen.
    let frames: [CGRect]
    var isBright = true
    var marked: Int? = 0

    var body: some View {
        Canvas { context, size in
            for (index, frame) in frames.enumerated().reversed() {
                let rect = CGRect(x: frame.minX * size.width, y: frame.minY * size.height, width: frame.width * size.width, height: frame.height * size.height)
                    .insetBy(dx: 1, dy: 1)
                let isMarked = index == marked
                context.fill(
                    Path(roundedRect: rect, cornerRadius: 3.5, style: .continuous),
                    with: .style(.foreground.opacity((isMarked ? 0.95 : 0.4) * (isBright ? 1 : 0.55)))
                )
            }
        }
        .accessibilityHidden(true)
    }
}
