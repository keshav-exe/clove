import SwiftUI

/// The Mac in four numbers, what needs a look, and what fills the disk. Every
/// part opens its page.
struct HomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let attention = HomeAttention.items(in: model)

        OverviewPage {
            PageHeader(title: "Home")
            StatStrip(stats: stats)

            SystemCharts(history: model.macCare.healthHistory, readings: [.processor, .memory])

            Card(title: "Needs a look", note: attention.isEmpty ? nil : attention.count.formatted()) {
                if attention.isEmpty {
                    Text("Nothing right now.").prose(13).foregroundStyle(Palette.inkSecondary).cardRow()
                }
                ForEach(attention) { HomeAttentionRow(item: $0) }
            }

            Card(title: "Storage") {
                Button("Open Storage") { model.show(.storage) }
                    .buttonStyle(.link)
            } content: {
                StorageBreakdown(store: model.storage) { kind in
                    model.storage.pinned = kind
                    model.show(.storage)
                }
                .cardRow(vertical: Metrics.spacingL)
            }
        }
        .navigationTitle("Home")
        .whileWindowVisible { await model.macCare.watchHealth() }
        .task { await model.cleanup.scanIfNeeded() }
        .task { await model.cleanup.scanLeftovers() }
        .task { await model.running.refresh(known: model.knownServers) }
        .task { await model.storage.scanIfNeeded() }
    }

    private var stats: [Stat] {
        let volume = model.storage.volume
        // "Shared" is a folder, not an agent.
        let agents = model.availableSources.count { $0.isAgentHome && $0 != .agents }
        let sessions = model.running.items(of: .agent).count
        let servers = model.running.items(of: .devServer).count
        let unused = model.cleanupCandidates.reduce(0) { $0 + $1.tokens }
        return [
            Stat(label: "Free space", value: volume.map { StorageFormat.gb($0.available) } ?? "–",
                 note: volume.map { "of \(StorageFormat.capacity($0.capacity))" } ?? "Not measured") { model.show(.storage) },
            Stat(label: "Skills", value: model.catalog.count.formatted(),
                 note: agents == 1 ? "for 1 agent" : "across \(agents) agents") { model.show(.library(.all)) },
            Stat(label: "Agent sessions", value: sessions.formatted(),
                 note: servers == 1 ? "and 1 dev server" : "and \(servers) dev servers") { model.show(.running) },
            Stat(label: "Unused tokens", value: unused.formatted(), note: "in every session") { model.show(.cleanup) },
        ]
    }
}

/// One thing worth a look: what it is, why, and a way straight to it. Items
/// fixed in System Settings carry their own button instead of a chevron.
private struct HomeAttentionRow: View {
    @Environment(AppModel.self) private var model
    let item: HomeAttention
    @State private var isHovered = false

    var body: some View {
        Button {
            if let action = item.action { action.perform() } else { model.show(item.destination) }
        } label: {
            HStack(spacing: Metrics.spacingM) {
                Image(systemName: item.symbolName)
                    .font(.system(size: 14))
                    .foregroundStyle(item.isWarning ? Palette.Vivid.orange : Palette.inkSecondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                RowLabel(title: item.title, detail: item.detail, wraps: true)
                if let action = item.action {
                    Text(action.title).prose(12, .medium).foregroundStyle(Palette.accent)
                } else {
                    Chevron()
                }
            }
            .cardRow()
            .background(isHovered ? Palette.hover : .clear)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
