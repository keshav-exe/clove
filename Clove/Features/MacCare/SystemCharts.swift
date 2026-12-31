import SwiftUI

enum SystemReading: CaseIterable, Identifiable {
    case processor, memory, network, disk
    var id: Self { self }
}

/// The Mac over the last three minutes, a card per reading: what it is now,
/// how it got there, and its low, average and peak.
struct SystemCharts: View {
    let history: [CareHealthSnapshot]
    var readings = SystemReading.allCases

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: Metrics.spacingL, alignment: .top)], spacing: Metrics.spacingL) {
            ForEach(readings) { SystemCard(reading: $0, history: history) }
        }
    }
}

private struct SystemCard: View {
    let reading: SystemReading
    let history: [CareHealthSnapshot]

    var body: some View {
        let now = history.last
        Card {
            VStack(alignment: .leading, spacing: 14) {
                header(now)
                TrendChart(series: series, ceiling: ceiling, format: format)
                summary
                if let now {
                    switch reading {
                    case .processor: CoreBars(cores: now.cores)
                    case .memory: MemoryBreakdown(snapshot: now)
                    case .network, .disk: EmptyView()
                    }
                }
            }
            .padding(Metrics.spacingL)
        }
    }

    private func header(_ now: CareHealthSnapshot?) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).prose(12).foregroundStyle(Palette.inkSecondary)
                Text(now.map(value) ?? "–")
                    .display(22)
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                ForEach(notes(now), id: \.0) { text, color in
                    HStack(spacing: 5) {
                        if let color { Circle().fill(color).frame(width: 6, height: 6) }
                        Text(text)
                    }
                }
            }
            .prose(12)
            .monospacedDigit()
            .foregroundStyle(Palette.inkSecondary)
        }
        .lineLimit(1)
    }

    private var summary: some View {
        // The low, average and peak of the first line, or of both added up.
        let values = history.map { snapshot in
            switch reading {
            case .processor: snapshot.cpuUsage
            case .memory: snapshot.memoryPercent
            case .network: snapshot.networkIn + snapshot.networkOut
            case .disk: (snapshot.diskRead + snapshot.diskWrite) * 1_000_000
            }
        }
        let average = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
        return HStack(spacing: 0) {
            ForEach([("Low", values.min()), ("Average", values.isEmpty ? nil : average), ("Peak", values.max())], id: \.0) { label, value in
                HStack(spacing: 5) {
                    Text(label).foregroundStyle(Palette.inkSecondary)
                    Text(value.map(format) ?? "–").monospacedDigit().foregroundStyle(Palette.ink)
                }
                .frame(maxWidth: .infinity, alignment: label == "Low" ? .leading : label == "Peak" ? .trailing : .center)
            }
        }
        .prose(12)
        .lineLimit(1)
    }

    private var title: String {
        switch reading {
        case .processor: "Processor"
        case .memory: "Memory"
        case .network: "Network"
        case .disk: "Disk activity"
        }
    }

    private func value(_ now: CareHealthSnapshot) -> String {
        switch reading {
        case .processor: format(now.cpuUsage)
        case .memory: format(now.memoryPercent)
        case .network: format(now.networkIn + now.networkOut)
        case .disk: format((now.diskRead + now.diskWrite) * 1_000_000)
        }
    }

    private func notes(_ now: CareHealthSnapshot?) -> [(String, Color?)] {
        guard let now else { return [] }
        switch reading {
        case .processor:
            return [("\(now.cpuCores) cores", nil), (String(format: "Load %.1f, %.1f, %.1f", now.load.0, now.load.1, now.load.2), nil)]
        case .memory:
            let pressure = switch now.memoryPressure {
            case .normal: "Normal pressure"
            case .warn: "High pressure"
            case .critical: "Critical pressure"
            }
            return [("\(now.memoryUsed.formatted(.byteCount(style: .memory))) of \(now.memoryTotal.formatted(.byteCount(style: .memory)))", nil), (pressure, nil)]
        case .network:
            return [("Down \(format(now.networkIn))", series[0].color), ("Up \(format(now.networkOut))", series[1].color)]
        case .disk:
            return [("Read \(format(now.diskRead * 1_000_000))", series[0].color), ("Write \(format(now.diskWrite * 1_000_000))", series[1].color)]
        }
    }

    private var series: [TrendSeries] {
        switch reading {
        case .processor:
            [TrendSeries(label: "Processor", values: history.map(\.cpuUsage), color: (history.last?.cpuUsage ?? 0) > CareHealthScore.highCPU ? Palette.Vivid.orange : Palette.mint)]
        case .memory:
            [TrendSeries(label: "Memory", values: history.map(\.memoryPercent), color: history.last?.memoryPressure == .normal ? Palette.accent : Palette.Vivid.orange)]
        case .network:
            [TrendSeries(label: "Down", values: history.map(\.networkIn), color: Palette.Vivid.blue),
             TrendSeries(label: "Up", values: history.map(\.networkOut), color: Palette.Vivid.violet)]
        case .disk:
            [TrendSeries(label: "Read", values: history.map { $0.diskRead * 1_000_000 }, color: Palette.Vivid.cyan),
             TrendSeries(label: "Write", values: history.map { $0.diskWrite * 1_000_000 }, color: Palette.Vivid.pink)]
        }
    }

    /// Shares have a natural top. Rates fit what's there, but never blow a few bytes up into a mountain.
    private var ceiling: Double? {
        switch reading {
        case .processor, .memory: 100
        case .network, .disk: series.flatMap(\.values).max().map { $0 < 100_000 } ?? true ? 100_000 : nil
        }
    }

    private func format(_ value: Double) -> String {
        switch reading {
        case .processor, .memory: "\(Int(value.rounded()))%"
        case .network, .disk: Self.rate(value)
        }
    }

    static func rate(_ bytes: Double) -> String {
        Int64(bytes).formatted(.byteCount(style: .decimal, spellsOutZero: false)) + "/s"
    }
}

/// Every core at once: a busy one stands out from an even load.
private struct CoreBars: View {
    let cores: [Double]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(cores.enumerated()), id: \.offset) { index, load in
                VStack(spacing: 4) {
                    GeometryReader { proxy in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Palette.track)
                            .overlay(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(load > CareHealthScore.highCPU ? Palette.Vivid.orange : Palette.mint)
                                    .frame(height: max(2, proxy.size.height * min(1, load / 100)))
                            }
                    }
                    .frame(height: 40)
                    Text((index + 1).formatted()).prose(10).monospacedDigit().foregroundStyle(Palette.inkSecondary)
                }
                .help("Core \(index + 1): \(Int(load.rounded()))%")
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: cores)
        .accessibilityElement()
        .accessibilityLabel("Load on each core")
        .accessibilityValue(cores.map { "\(Int($0.rounded()))%" }.joined(separator: ", "))
    }
}

/// What memory is holding, drawn to scale over its legend.
private struct MemoryBreakdown: View {
    let snapshot: CareHealthSnapshot

    var body: some View {
        let parts = [
            ("Apps", snapshot.memoryApps, Palette.Vivid.blue),
            ("System", snapshot.memoryWired, Palette.Vivid.violet),
            ("Compressed", snapshot.memoryCompressed, Palette.Vivid.orange),
            ("Swap", snapshot.swapUsed, Palette.Vivid.red),
        ]
        // Swap lives on the disk, so it's in the legend but not in the bar.
        let inMemory = parts.dropLast()
        VStack(alignment: .leading, spacing: 10) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(inMemory, id: \.0) { _, bytes, color in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(color)
                            .frame(width: max(2, (proxy.size.width - 6) * Double(bytes) / Double(max(1, snapshot.memoryTotal))))
                    }
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Palette.track)
                }
            }
            .frame(height: 12)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Metrics.spacingL), GridItem(.flexible())], spacing: 5) {
                ForEach(parts, id: \.0) { name, bytes, color in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous).fill(color).frame(width: 8, height: 8)
                        Text(name).foregroundStyle(Palette.inkSecondary)
                        Spacer(minLength: 4)
                        Text(bytes.formatted(.byteCount(style: .memory, spellsOutZero: false))).monospacedDigit().foregroundStyle(Palette.ink)
                    }
                }
            }
            .prose(12)
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The health score as a dial.
struct ScoreRing: View {
    let score: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Palette.track, lineWidth: 7)
            Circle()
                .trim(from: 0, to: Double(score) / 100)
                .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(score.formatted())
                .display(24)
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
        }
        .frame(width: 72, height: 72)
        .padding(3.5)
        .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: score)
        .accessibilityElement()
        .accessibilityLabel("Health score")
        .accessibilityValue("\(score) out of 100")
    }

    private var tint: Color {
        switch score {
        case 65...: Palette.mint
        case 45...: Palette.Vivid.yellow
        default: Palette.Vivid.red
        }
    }
}
