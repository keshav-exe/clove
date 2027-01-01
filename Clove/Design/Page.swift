import SwiftUI

/// A page's name, a fact about it, and its main control.
struct PageHeader<Trailing: View>: View {
    let title: String
    var summary: String?
    /// What isn't obvious about the page, behind an ⓘ beside its name.
    var info: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .top, spacing: Metrics.spacingL) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(title)
                        .display(22)
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let info { InfoButton(info) }
                }
                if let summary {
                    Text(summary)
                        .prose(13)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: 520, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, Metrics.spacingL)
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, summary: String? = nil, info: String? = nil) {
        self.init(title: title, summary: summary, info: info) { EmptyView() }
    }
}

extension View {
    /// Every page's margins and reading width.
    func pageColumn() -> some View {
        padding(.horizontal, Metrics.spacingXL)
            .padding(.top, Metrics.spacingL)
            .padding(.bottom, 48)
            .frame(maxWidth: Metrics.pageMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}

/// A scrolling overview page.
struct OverviewPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) { content }
                .pageColumn()
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Palette.background)
    }
}

/// A page of rows you can pick. Picking one opens it in the inspector; the
/// arrow keys move the pick and keep it in view.
struct ListPage<ID: Hashable, Content: View>: View {
    @Binding var selection: ID?
    /// Every row's id in on-screen order, for the arrow keys.
    let order: [ID]
    @ViewBuilder let content: Content

    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Metrics.sectionSpacing) { content }
                    .pageColumn()
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Palette.background)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(.downArrow) { step(1, proxy) }
            .onKeyPress(.upArrow) { step(-1, proxy) }
            .onKeyPress(.escape) {
                guard selection != nil else { return .ignored }
                selection = nil
                return .handled
            }
        }
    }

    private func step(_ delta: Int, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        guard !order.isEmpty else { return .ignored }
        let current = selection.flatMap { order.firstIndex(of: $0) }
        let next = current.map { min(order.count - 1, max(0, $0 + delta)) } ?? (delta > 0 ? 0 : order.count - 1)
        selection = order[next]
        proxy.scrollTo(order[next])
        return .handled
    }
}

/// A card row you can pick. Hover and selection are fills, never weight or
/// size changes, so nothing moves under the pointer.
struct SelectableRow<ID: Hashable, Content: View>: View {
    let id: ID
    @Binding var selection: ID?
    @ViewBuilder let content: Content

    @State private var isHovered = false

    private var isSelected: Bool { selection == id }

    var body: some View {
        content
            .cardRow()
            .background(isSelected ? Palette.selection : isHovered ? Palette.hover : .clear)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .onTapGesture { selection = id }
            .id(id)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection = id }
    }
}
