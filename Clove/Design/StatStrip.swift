import SwiftUI

struct Stat: Identifiable {
    let label: String
    let value: String
    let note: String
    /// 0...1 draws a level under the value.
    var level: Double?
    var warns = false
    var open: (() -> Void)?

    var id: String { label }
}

/// A page's key numbers in one card: equal columns split by hairlines, two
/// across when the page is narrow.
struct StatStrip: View {
    let stats: [Stat]
    @State private var width: Double = Metrics.pageMaxWidth

    private var columns: Int {
        switch stats.count {
        case ...3: stats.count
        case 4: width < 560 ? 2 : 4
        default: width < 560 ? 2 : 3
        }
    }

    var body: some View {
        Card {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: 0) {
                ForEach(stats) { StatCell(stat: $0) }
            }
            .padding(.trailing, -1)
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }
}

private struct StatCell: View {
    let stat: Stat
    @State private var isHovered = false

    var body: some View {
        if let open = stat.open {
            Button(action: open) { cell }
                .buttonStyle(.plain)
                .background(isHovered ? Palette.hover : .clear)
                .onHover { isHovered = $0 }
        } else {
            cell
        }
    }

    private var cell: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(stat.label)
                .prose(12)
                .foregroundStyle(Palette.inkSecondary)
            Text(stat.value)
                .display(20)
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
            Text(stat.note)
                .prose(12)
                .monospacedDigit()
                .foregroundStyle(Palette.inkSecondary)
            if let level = stat.level {
                LevelBar(level: level, warns: stat.warns)
                    .padding(.top, 6)
            }
        }
        .lineLimit(1)
        .padding(Metrics.spacingL)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .trailing) { Rectangle().fill(Palette.ring).frame(width: 1) }
        .overlay(alignment: .bottom) { Hairline() }
        .contentShape(.rect)
        .help(stat.note)
        .accessibilityElement(children: .combine)
    }
}

/// How full something is: neutral, or orange when it needs attention.
struct LevelBar: View {
    let level: Double
    let warns: Bool

    var body: some View {
        Capsule()
            .fill(Palette.track)
            .overlay {
                GeometryReader { proxy in
                    Capsule()
                        .fill(warns ? Palette.Vivid.orange : Palette.inkSecondary)
                        .frame(width: proxy.size.width * min(1, max(0, level)))
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
    }
}
