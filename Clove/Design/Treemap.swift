import SwiftUI

/// Things by size, as tiles: the bigger the tile, the more it holds. Laid out
/// squarified, so tiles stay close to square and easy to compare.
struct Treemap<Item: Identifiable>: View {
    let items: [Item]
    let size: (Item) -> Double
    let name: (Item) -> String
    let detail: (Item) -> String
    let open: (Item) -> Void
    @State private var hovered: Item.ID?

    var body: some View {
        let sizes = items.map(size)
        let largest = sizes.first ?? 1
        GeometryReader { proxy in
            let frames = Self.frames(sizes, in: CGRect(origin: .zero, size: proxy.size))
            ForEach(Array(zip(items, frames)), id: \.0.id) { item, frame in
                let tile = frame.insetBy(dx: 1, dy: 1)
                if tile.width > 2, tile.height > 2 {
                    Button { open(item) } label: {
                        RoundedRectangle(cornerRadius: min(6, min(tile.width, tile.height) / 4), style: .continuous)
                            .fill(Palette.accent.opacity((hovered == item.id ? 0.16 : 0) + 0.12 + 0.4 * (size(item) / largest).squareRoot()))
                            .overlay(alignment: .topLeading) { label(item, in: tile.size) }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? item.id : hovered == item.id ? nil : hovered }
                    .help("\(name(item)) · \(detail(item))")
                    .frame(width: tile.width, height: tile.height)
                    .offset(x: tile.minX, y: tile.minY)
                }
            }
        }
        .animation(.easeOut(duration: 0.12), value: hovered)
    }

    @ViewBuilder
    private func label(_ item: Item, in size: CGSize) -> some View {
        if size.width > 52, size.height > 22 {
            VStack(alignment: .leading, spacing: 1) {
                Text(name(item)).prose(12, .medium).foregroundStyle(Palette.ink)
                if size.height > 40 { Text(detail(item)).prose(11).monospacedDigit().foregroundStyle(Palette.ink.opacity(0.75)) }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 7)
            .padding(.vertical, size.height > 34 ? 6 : 3)
        }
    }

    /// Squarified layout (Bruls, Huizing, van Wijk): fill the short side with a
    /// row for as long as adding to it makes its tiles squarer. Biggest first.
    static func frames(_ sizes: [Double], in bounds: CGRect) -> [CGRect] {
        let total = sizes.reduce(0, +)
        guard total > 0, bounds.width > 0, bounds.height > 0 else { return sizes.map { _ in .zero } }
        let scale = bounds.width * bounds.height / total
        let areas = sizes.map { $0 * scale }
        var frames: [CGRect] = []
        var free = bounds
        var start = 0

        func worst(_ range: Range<Int>, along side: Double) -> Double {
            let sum = areas[range].reduce(0, +)
            guard sum > 0, side > 0, let high = areas[range].max(), let low = areas[range].min(), low > 0 else { return .infinity }
            return max(side * side * high / (sum * sum), sum * sum / (side * side * low))
        }

        while start < areas.count {
            let side = min(free.width, free.height)
            var end = start + 1
            while end < areas.count, worst(start..<end + 1, along: side) <= worst(start..<end, along: side) { end += 1 }
            let sum = areas[start..<end].reduce(0, +)
            let depth = side > 0 ? sum / side : 0
            var cursor = 0.0
            for area in areas[start..<end] {
                let length = depth > 0 ? area / depth : 0
                frames.append(free.width >= free.height
                    ? CGRect(x: free.minX, y: free.minY + cursor, width: depth, height: length)
                    : CGRect(x: free.minX + cursor, y: free.minY, width: length, height: depth))
                cursor += length
            }
            if free.width >= free.height {
                free = CGRect(x: free.minX + depth, y: free.minY, width: max(0, free.width - depth), height: free.height)
            } else {
                free = CGRect(x: free.minX, y: free.minY + depth, width: free.width, height: max(0, free.height - depth))
            }
            start = end
        }
        return frames
    }
}
