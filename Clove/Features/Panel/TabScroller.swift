import SwiftUI

/// The tabs beside the notch. When they all fit, they simply sit against the
/// island's edge. When they don't, two show in full, the picked one on the
/// right, and the next one over peeks in half under a chevron, blurring away
/// the further it is out of reach. A click on the chevron, or a swipe, moves
/// a tab at a time and always lands square on one.
struct TabScroller: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tab: PanelBlock

    @Namespace private var pill
    @State private var position = ScrollPosition()
    @State private var offset: CGFloat = 0
    @State private var room: CGFloat = 0

    /// Each tab's slot: the 28pt button and its breathing room.
    static let slot: CGFloat = 32
    /// How much of a hidden neighbour shows past each edge.
    static let peek: CGFloat = 18
    static let shown = 2

    private var tabs: [PanelBlock] { model.settings.stripTabs }
    private var fits: Bool { CGFloat(tabs.count) * Self.slot <= room }
    private var lastPage: CGFloat { CGFloat(max(0, tabs.count - Self.shown)) * Self.slot }

    var body: some View {
        Color.clear
            .frame(height: 24)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            .overlay(alignment: .trailing) {
                if fits {
                    row
                } else {
                    carousel
                }
            }
    }

    private var row: some View {
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, block in
                slot(block, index: index)
            }
        }
        .animation(motion, value: tab)
    }

    private var carousel: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 0) {
                Color.clear.frame(width: Self.peek)
                ForEach(Array(tabs.enumerated()), id: \.element) { index, block in
                    slot(block, index: index)
                        .peekEffect()
                }
                Color.clear.frame(width: Self.peek)
            }
            .animation(motion, value: tab)
        }
        .frame(width: Self.peek * 2 + CGFloat(Self.shown) * Self.slot)
        .scrollIndicators(.never)
        .scrollTargetBehavior(SlotSnap())
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, new in offset = new }
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(0.25), .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.peek)
                Color.black
                LinearGradient(colors: [.black, .black.opacity(0.25)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: Self.peek)
            }
        }
        .overlay(alignment: .leading) {
            if offset > 1 {
                PageChevron(direction: .leading) { page(by: -Self.shown) }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .overlay(alignment: .trailing) {
            if offset < lastPage - 1 {
                PageChevron(direction: .trailing) { page(by: Self.shown) }
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: offset > 1)
        .animation(.easeOut(duration: 0.16), value: offset < lastPage - 1)
        .onAppear { reveal(tab, animated: false) }
        .onChange(of: tab) { _, new in reveal(new, animated: true) }
    }

    private func slot(_ block: PanelBlock, index: Int) -> some View {
        let isPicked = block == tab
        return Group {
            if block == .shotput {
                ExtensionTabButton(block: block, isPicked: isPicked) { pick(block) }
            } else {
                TabButton(block: block, isPicked: isPicked) { pick(block) }
            }
        }
        .background {
            if isPicked {
                Capsule()
                    .fill(Color.primary.opacity(0.14))
                    .matchedGeometryEffect(id: "pill", in: pill)
            }
        }
        .frame(width: Self.slot)
        // An extension, not one of Clove's own: set apart by a hairline.
        .overlay(alignment: .leading) {
            if block == .shotput, index > 0 {
                Capsule()
                    .fill(Color.primary.opacity(0.16))
                    .frame(width: 1, height: 12)
                    .offset(x: -0.5)
            }
        }
        .help("\(block.title) (⌘\(index + 1))")
    }

    private var motion: Animation? {
        reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.18)
    }

    private func pick(_ block: PanelBlock) {
        model.settings.panelBlock = block
    }

    /// The picked tab takes the right-hand place, however it was picked:
    /// clicked, ⌘-numbered, or opened by a drop on the notch.
    private func reveal(_ block: PanelBlock, animated: Bool) {
        guard !fits, let index = tabs.firstIndex(of: block) else { return }
        scroll(to: CGFloat(index - (Self.shown - 1)) * Self.slot, animated: animated)
    }

    private func page(by tabs: Int) {
        scroll(to: (offset / Self.slot).rounded() * Self.slot + CGFloat(tabs) * Self.slot, animated: true)
    }

    private func scroll(to x: CGFloat, animated: Bool) {
        let target = min(max(0, x), lastPage)
        if animated, !reduceMotion {
            withAnimation(.spring(duration: 0.42, bounce: 0.14)) { position.scrollTo(x: target) }
        } else {
            position.scrollTo(x: target)
        }
    }
}

/// Lands square on a tab, never between two.
private struct SlotSnap: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let last = max(0, context.contentSize.width - context.containerSize.width)
        let snapped = (target.rect.minX / TabScroller.slot).rounded() * TabScroller.slot
        target.rect.origin.x = min(max(0, snapped), last)
    }
}

/// A chevron over the peeking tab. The tab beneath is already blurred, so
/// the chevron needs no plate of its own: just a soft shadow to lift it.
private struct PageChevron: View {
    let direction: HorizontalEdge
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: direction == .leading ? "chevron.left" : "chevron.right")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(isHovered ? 1 : 0.82))
                .shadow(color: .black.opacity(0.9), radius: 4)
                .offset(x: isHovered ? (direction == .leading ? -1.5 : 1.5) : 0)
                .frame(width: TabScroller.peek, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(ChevronPress())
        .onHover { isHovered = $0 }
        .animation(.spring(duration: 0.22, bounce: 0.3), value: isHovered)
        .accessibilityLabel(direction == .leading ? "Earlier tabs" : "More tabs")
    }
}

private struct ChevronPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .animation(.spring(duration: 0.16, bounce: 0.4), value: configuration.isPressed)
    }
}

private extension View {
    /// A progressive blur toward each edge: a tab in a full place is crisp,
    /// one in a peek is blurred, faint and a little small, and everything in
    /// between follows its position as it slides. Worked out per tab on the
    /// render server's side, so a still strip costs nothing.
    func peekEffect() -> some View {
        visualEffect { content, proxy in
            // The scroll view's visible bounds, in this tab's own coordinates.
            guard let visible = proxy.bounds(of: .scrollView) else { return content.blur(radius: 0).scaleEffect(1).opacity(1) }
            let midX = proxy.size.width / 2
            let slot = TabScroller.slot
            let firstFull = visible.minX + TabScroller.peek + slot / 2
            let lastFull = visible.maxX - TabScroller.peek - slot / 2
            let out = max(firstFull - midX, midX - lastFull, 0)
            let amount = min(1, out / slot)
            return content
                .blur(radius: 3 * amount)
                .scaleEffect(1 - 0.22 * amount)
                .opacity(1 - 0.5 * amount)
        }
    }
}
