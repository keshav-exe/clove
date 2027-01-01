import SwiftUI

/// The disk drawn to scale over a legend of its kinds. Resting on a part of
/// either picks it out in both; clicking picks it for good.
struct StorageBreakdown: View {
    let store: StorageStore
    var pinned: StorageKind?
    var height: Double = 24
    let pick: (StorageKind) -> Void
    @State private var hovered: StorageKind?

    var body: some View {
        let focus = hovered ?? pinned
        VStack(alignment: .leading, spacing: 14) {
            StorageBar(store: store, focus: focus, height: height, hover: hover, pick: pick)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 178), spacing: Metrics.spacingL)], spacing: 2) {
                ForEach(StorageKind.allCases) { kind in
                    LegendItem(kind: kind, size: StorageFormat.gb(store.bytes(of: kind)), isPinned: pinned == kind, isHovered: hovered == kind) { pick(kind) }
                        .onHover { hover(kind, $0) }
                        .help(store.note(for: kind))
                }
            }
            // The hover fills reach past the text, which lines up with the bar.
            .padding(.horizontal, -Metrics.spacingS)
            .padding(.vertical, -6)
        }
    }

    private func hover(_ kind: StorageKind, _ isInside: Bool) {
        if isInside { hovered = kind } else if hovered == kind { hovered = nil }
    }
}

/// Solid segments that glide to their new widths as a scan or a clear changes
/// them. Nothing is drawn while nothing changes.
private struct StorageBar: View {
    let store: StorageStore
    let focus: StorageKind?
    let height: Double
    let hover: (StorageKind, Bool) -> Void
    let pick: (StorageKind) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let gap = 2.0
    private static let radius = 4.0

    var body: some View {
        let sizes = StorageKind.allCases.map { store.bytes(of: $0) }
        let kinds = StorageKind.allCases.filter { share($0) > 0.0005 }
        GeometryReader { proxy in
            let room = max(0, proxy.size.width - Self.gap * Double(kinds.count))
            HStack(spacing: Self.gap) {
                ForEach(kinds) { kind in
                    RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                        .fill(kind.tint)
                        .opacity(focus == nil || focus == kind ? 1 : 0.28)
                        .frame(width: max(3, room * share(kind)))
                        .contentShape(.rect)
                        .onHover { hover(kind, $0) }
                        .onTapGesture { pick(kind) }
                }
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .fill(Palette.track)
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: sizes)
        .animation(.easeOut(duration: 0.12), value: focus)
        .accessibilityElement()
        .accessibilityLabel("Disk usage")
        .accessibilityValue("\(StorageFormat.gb(store.used)) of \(StorageFormat.capacity(store.capacity)) used")
    }

    private func share(_ kind: StorageKind) -> Double {
        store.capacity > 0 ? Double(store.bytes(of: kind)) / Double(store.capacity) : 0
    }
}

private struct LegendItem: View {
    let kind: StorageKind
    let size: String
    let isPinned: Bool
    let isHovered: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            HStack(spacing: Metrics.spacingS) {
                StorageDot(kind: kind)
                Text(kind.title).foregroundStyle(Palette.ink)
                Spacer(minLength: Metrics.spacingXS)
                Text(size).monospacedDigit().foregroundStyle(Palette.inkSecondary)
            }
            .prose(12)
            .lineLimit(1)
            .padding(.horizontal, Metrics.spacingS)
            .frame(height: 28)
            .background(isPinned ? Palette.selection : isHovered ? Palette.hover : .clear, in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPinned ? .isSelected : [])
    }
}

struct StorageDot: View {
    let kind: StorageKind

    var body: some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(kind.tint)
            .frame(width: 8, height: 8)
            .help(kind.title)
            .accessibilityHidden(true)
    }
}

/// The disk in the notch: what's free, the bar, the kinds, and the one thing
/// worth clearing. Clearing opens Clove, which asks first.
struct StoragePanel: View {
    let store: StorageStore
    let openClear: (StorageClean) -> Void
    let openKind: (StorageKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.islandGap) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(StorageFormat.gb(store.available)) free")
                    .display(18)
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                Text("of \(StorageFormat.capacity(store.capacity))")
                    .prose(12)
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
                Button("Rescan", systemImage: "arrow.clockwise", action: store.rescan)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.inkSecondary)
                    .disabled(store.isBusy)
                    .help("Measure the disk again")
            }
            StorageBreakdown(store: store, height: 18, pick: openKind)
            if store.advice != .nothing {
                IslandHairline()
                advice
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .islandPadding()
    }

    private var advice: some View {
        HStack {
            Text(store.advice.shortText)
                .prose(12)
                .monospacedDigit()
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
            Spacer()
            switch store.advice {
            case .clean(let clean, _):
                Button(clean.verb) { openClear(clean) }.disabled(store.isBusy)
            case .needsAccess:
                Button("Allow…", action: StorageStore.openFullDiskAccessSettings)
            case .busy:
                Loader()
            case .unmeasured, .nothing:
                EmptyView()
            }
        }
    }
}
