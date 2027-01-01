import SwiftUI

/// A search bar and, once you type, up to nine results under it.
struct LauncherView: View {
    static let width: CGFloat = 620
    static let barHeight: CGFloat = 58
    static let rowHeight: CGFloat = 46
    static let listPadding: CGFloat = 8
    static let radius: CGFloat = 24

    @Bindable var launcher: LauncherModel
    @FocusState private var isFocused: Bool

    static func height(rows: Int, isEmptyResult: Bool) -> CGFloat {
        if isEmptyResult { return barHeight + rowHeight }
        return rows == 0 ? barHeight : barHeight + CGFloat(rows) * rowHeight + listPadding * 2
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search", text: $launcher.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 21))
                    .focused($isFocused)
                    .accessibilityLabel("Search Clove")
            }
            .padding(.horizontal, 20)
            .frame(height: Self.barHeight)

            if !launcher.results.isEmpty {
                hairline
                VStack(spacing: 0) {
                    ForEach(Array(launcher.results.enumerated()), id: \.element.id) { index, item in
                        LauncherRow(launcher: launcher, item: item, number: index + 1, isSelected: index == launcher.selection)
                    }
                }
                .padding(Self.listPadding)
            } else if launcher.foundNothing {
                hairline
                Text("No results")
                    .prose(13)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.rowHeight)
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: launcher.openings, initial: true) { isFocused = true }
    }

    private var hairline: some View {
        Rectangle().fill(.primary.opacity(0.1)).frame(height: 0.5)
    }
}

private struct LauncherRow: View {
    let launcher: LauncherModel
    let item: LauncherItem
    let number: Int
    let isSelected: Bool

    var body: some View {
        let isArmed = launcher.armed == item.id
        let detail = launcher.detail(for: item)
        HStack(spacing: 12) {
            Group {
                if launcher.busy == item.id {
                    Loader()
                } else {
                    Image(systemName: item.symbol)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                }
            }
            .frame(width: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .prose(14, .medium)
                if !detail.isEmpty {
                    Text(detail)
                        .prose(11.5)
                        .foregroundStyle(isArmed ? AnyShapeStyle(Palette.Vivid.red) : AnyShapeStyle(.secondary))
                }
            }
            .lineLimit(1)

            Spacer(minLength: 8)

            if isSelected, item.isInsertable {
                Text("⌥↩ copy")
                    .prose(11)
                    .foregroundStyle(.secondary)
            }
            KeyHint(symbol: isSelected ? "↩" : "⌘\(number)")
        }
        .padding(.horizontal, 12)
        .frame(height: LauncherView.rowHeight)
        .background(.primary.opacity(isSelected ? 0.1 : 0), in: .rect(cornerRadius: 10, style: .continuous))
        .contentShape(.rect)
        // Follows the pointer only when it moves, so results appearing under a
        // still pointer don't take the selection.
        .onContinuousHover { phase in
            if case .active = phase, LauncherController.pointerMoved { launcher.select(item) }
        }
        .onTapGesture {
            launcher.select(item)
            launcher.run(copying: NSEvent.modifierFlags.contains(.option))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { launcher.select(item); launcher.run() }
    }
}
