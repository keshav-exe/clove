import SwiftUI

/// The last minute at the board's three-second cadence. No samples survive
/// closing Now, and an empty slot never stands in for a zero.
struct NowHistory {
    static let capacity = 20
    private var slots: [CareVitals] = []
    private var next = 0

    mutating func append(_ sample: CareVitals) {
        guard (0...100).contains(sample.cpu), (0...100).contains(sample.memory) else { return }
        if slots.count < Self.capacity {
            slots.append(sample)
        } else {
            slots[next] = sample
        }
        next = (next + 1) % Self.capacity
    }

    var samples: [CareVitals] {
        guard slots.count == Self.capacity, next != 0 else { return slots }
        return Array(slots[next...] + slots[..<next])
    }
}

struct LiveMeters: View {
    @Environment(AppModel.self) private var model
    @State private var history = NowHistory()

    var body: some View {
        ActivityMeters(samples: history.samples)
            .task {
                history = NowHistory()
                await model.macCare.watchVitals { history.append($0) }
            }
    }
}

struct ActivityMeters: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    let samples: [CareVitals]

    var body: some View {
        let latest = samples.last
        Button {
            openInClove(model, .running, closePanel: closePanel)
        } label: {
            HStack(spacing: 24) {
                Instrument(title: "CPU", readings: samples.map(\.cpu),
                           color: (latest?.cpu ?? 0) >= 85 ? Palette.Vivid.orange : Palette.mint)
                Instrument(title: "Memory", readings: samples.map(\.memory), color: memoryTint)
            }
        }
        .buttonStyle(NowButtonStyle())
        .help("Open Activity • CPU and memory across your Mac")
        .accessibilityLabel("Activity")
        .accessibilityValue(latest.map {
            "CPU \(Int($0.cpu.rounded())) percent, memory \(Int($0.memory.rounded())) percent, \($0.pressure.rawValue) memory pressure"
        } ?? "Measuring CPU and memory")
        .accessibilityHint("Opens Activity in Clove")
    }

    private var memoryTint: Color {
        switch samples.last?.pressure {
        case .critical: Palette.Vivid.red
        case .warn: Palette.Vivid.yellow
        default: Palette.accent
        }
    }
}

/// A meter works from the first reading. The trace beside the number only
/// draws intervals that have actually been measured, on a fixed 0–100 scale.
private struct Instrument: View {
    let title: String
    let readings: [Double]
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Text(title).prose(12, .medium).foregroundStyle(.secondary)
                TrendLine(values: readings, color: color, top: 100, capacity: NowHistory.capacity)
                .frame(height: 20)
                Text(readings.last.map { "\(Int($0.rounded()))%" } ?? "—")
                    .display(19)
                    .monospacedDigit()
                    .frame(width: 58, alignment: .trailing)
            }
            Capsule()
                .fill(Palette.track)
                .overlay {
                    GeometryReader { proxy in
                        Capsule().fill(color).frame(width: proxy.size.width * min(1, max(0, (readings.last ?? 0) / 100)))
                    }
                }
                .frame(height: 5)
        }
        .lineLimit(1)
    }
}

struct LiveTopApps: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TopApps(groups: Self.busiest(model.running.activity))
    }

    /// RunningStore ranks apps and command groups by CPU. Its baseline
    /// sample contains only zeros, before a rate can be calculated.
    static func busiest(_ ranked: [AppActivity]) -> [AppActivity] {
        Array(ranked.lazy.filter { !$0.isClove && $0.cpu.isFinite && $0.cpu > 0 }.prefix(2))
    }
}

struct TopApps: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    let groups: [AppActivity]

    var body: some View {
        Button {
            openInClove(model, .running, closePanel: closePanel)
        } label: {
            HStack(spacing: 12) {
                Text("Top CPU")
                    .foregroundStyle(.secondary)
                    .fixedSize()
                if groups.isEmpty {
                    Text("Measuring…")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(groups) { group in
                        HStack(spacing: 5) {
                            if let path = group.bundlePath {
                                Image(nsImage: AppIconCache.icon(path)).resizable().frame(width: 17, height: 17)
                            } else {
                                Image(systemName: "terminal").frame(width: 17).foregroundStyle(.secondary)
                            }
                            Text(group.name).lineLimit(1)
                            Text(Self.cpu(group.cpu))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .prose(11.5, .medium)
            .frame(height: 18)
        }
        .buttonStyle(NowButtonStyle())
        .accessibilityLabel("Top CPU users")
        .accessibilityValue(groups.isEmpty ? "Measuring" : groups.map { "\($0.name), \(Self.cpu($0.cpu)) of one core" }.joined(separator: ", "))
        .accessibilityHint("Opens Activity in Clove")
        .help("Open Activity • 100% per CPU core")
    }

    private static func cpu(_ value: Double) -> String {
        value < 0.1 ? "<0.1%" : String(format: value < 10 ? "%.1f%%" : "%.0f%%", value)
    }
}
