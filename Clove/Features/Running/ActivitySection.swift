import AppKit
import SwiftUI

extension ProcessInfo.ThermalState {
    var word: String {
        switch self {
        case .nominal: "Cool"
        case .fair: "Warm"
        case .serious: "Hot"
        case .critical: "Very hot"
        @unknown default: "Unknown"
        }
    }

    var advice: String {
        switch self {
        case .nominal: "Not working hard"
        case .fair: "A few things are busy"
        case .serious: "macOS is slowing down to cool off"
        case .critical: "Quit what you aren't using"
        @unknown default: "No reading"
        }
    }
}

enum ActivitySort: String, CaseIterable {
    case processor, memory

    var title: String {
        switch self {
        case .processor: "CPU"
        case .memory: "Memory"
        }
    }
}

/// Apps and commands by what they cost: every helper process counted with the
/// app that started it, so Cursor is one row, not forty. Click a column to sort.
struct ActivitySection: View {
    let groups: [AppActivity]
    let running: RunningStore
    @AppStorage("activity.sort") private var sort = ActivitySort.processor
    @State private var showsAll = false
    @State private var isWide = true

    private static let limit = 8

    var body: some View {
        let sorted = sort == .memory ? groups.sorted { $0.memoryBytes > $1.memoryBytes } : groups

        Card(title: "Apps and commands") {
            if groups.count > Self.limit {
                Button(showsAll ? "Show Fewer" : "Show All") { showsAll.toggle() }
                    .buttonStyle(.link)
            }
        } content: {
            if groups.isEmpty {
                SkeletonRows()
            } else {
                HStack(spacing: Metrics.spacingM) {
                    Text("Name").foregroundStyle(Palette.inkSecondary)
                    Spacer()
                    if isWide {
                        Text("Last minute").foregroundStyle(Palette.inkSecondary).frame(width: ActivityRow.trendWidth, alignment: .leading)
                    }
                    column(.processor, width: ActivityRow.cpuWidth)
                        .help("100% is one core working flat out")
                    column(.memory, width: ActivityRow.memoryWidth)
                }
                .prose(12)
                .padding(.horizontal, Metrics.spacingL)
                .frame(height: 32)
                .overlay(alignment: .bottom) { Hairline() }
                ForEach(sorted.prefix(showsAll ? 40 : Self.limit)) { ActivityRow(running: running, group: $0, sort: sort, showsTrend: isWide) }
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width > 480 } action: { isWide = $0 }
    }

    private func column(_ column: ActivitySort, width: Double) -> some View {
        Button { sort = column } label: {
            HStack(spacing: 3) {
                if sort == column { Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)) }
                Text(column.title)
            }
            .foregroundStyle(sort == column ? Palette.ink : Palette.inkSecondary)
            .frame(width: width, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(column.title)")
        .accessibilityAddTraits(sort == column ? .isSelected : [])
    }
}

private struct ActivityRow: View {
    static let cpuWidth = 64.0
    static let memoryWidth = 76.0
    static let trendWidth = 84.0

    let running: RunningStore
    let group: AppActivity
    let sort: ActivitySort
    let showsTrend: Bool
    @State private var isHovered = false
    @State private var isExpanded = false
    @State private var isConfirming = false

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            ActivityIcon(group: group)
            HStack(spacing: 6) {
                Text(group.name).prose(13, .medium).foregroundStyle(Palette.ink).lineLimit(1)
                if group.processCount > 1 {
                    Text(group.processCount.formatted()).prose(12).monospacedDigit().foregroundStyle(Palette.inkSecondary)
                    Chevron(isOpen: isExpanded)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isStopping {
                Text("Stopping…").prose(12).foregroundStyle(Palette.inkSecondary)
            } else if isHovered, !group.isClove {
                Button(verb) { isConfirming = true }.controlSize(.small)
            }
            if showsTrend {
                let values = running.cpuHistory[group.id] ?? []
                // Each on its own scale, from a fifth of a core up, so idling stays flat.
                TrendLine(values: values, color: Palette.mint, top: max(20, values.max() ?? 0), capacity: RunningStore.cpuHistoryCapacity, lineWidth: 1.25)
                    .frame(width: Self.trendWidth, height: 22)
            }
            numbers(cpu: group.cpu, memory: group.memoryBytes, isMember: false)
        }
        .cardRow(vertical: 6)
        .background(isHovered ? Palette.hover : .clear)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture { if group.processCount > 1 { isExpanded.toggle() } }
        .contextMenu { Button("\(verb)…") { isConfirming = true }.disabled(group.isClove || isStopping) }
        .confirmationDialog("\(verb) \(group.name)?", isPresented: $isConfirming) {
            Button(verb, role: .destructive) { running.end(group) }
        } message: {
            Text(isApp
                ? "\(group.name) quits the way it would from its own menu, so it can ask about unsaved work."
                : "Clove asks it to stop, the way pressing Control-C would.")
        }
        .accessibilityElement(children: .combine)

        if isExpanded {
            VStack(spacing: 6) {
                ForEach(group.members) { member in
                    HStack(spacing: Metrics.spacingM) {
                        Text(member.name)
                            .prose(12)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        numbers(cpu: member.cpu, memory: member.memoryBytes, isMember: true)
                    }
                }
                if group.processCount > group.members.count {
                    Text("and \(group.processCount - group.members.count) more")
                        .prose(12)
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.leading, 22 + Metrics.spacingM)
            .cardRow()
        }
    }

    @ViewBuilder
    private func numbers(cpu: Double, memory: Int64, isMember: Bool) -> some View {
        RowValue(text: String(format: "%.1f%%", cpu), tint: isMember || sort != .processor ? Palette.inkSecondary : Palette.ink, width: Self.cpuWidth)
        RowValue(text: memory.formatted(.byteCount(style: .memory)), tint: isMember || sort != .memory ? Palette.inkSecondary : Palette.ink, width: Self.memoryWidth)
    }

    private var isApp: Bool { group.bundlePath != nil }
    private var verb: String { isApp ? "Quit" : "Stop" }
    private var isStopping: Bool { running.stopping.contains(group.rootPID) }
}

/// An app's own icon, or a terminal glyph for a command.
private struct ActivityIcon: View {
    let group: AppActivity

    var body: some View {
        Group {
            if let path = group.bundlePath {
                Image(nsImage: ActivityIcons.icon(path))
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "terminal")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

@MainActor
private enum ActivityIcons {
    static var cache: [String: NSImage] = [:]

    static func icon(_ path: String) -> NSImage {
        if let cached = cache[path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: path)
        cache[path] = image
        return image
    }
}
