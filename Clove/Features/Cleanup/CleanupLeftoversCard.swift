import SwiftUI

/// Browser builds, npx installs, and old Claude Code versions agents left on
/// disk. Outdated ones start checked; the newest of each stays unchecked.
struct CleanupLeftoversCard: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirming = false
    @State private var showsAll = false
    private static let limit = 8

    private var cleanup: CleanupStore { model.cleanup }

    var body: some View {
        Card(title: "Agent downloads", note: note) {
            if cleanup.isRemovingLeftovers {
                Loader()
            } else if !cleanup.selectedLeftovers.isEmpty, cleanup.leftoverResult == nil {
                Button("Move \(cleanup.selectedLeftovers.count) to Trash…") { isConfirming = true }
                    .buttonStyle(.link)
            }
        } content: {
            switch cleanup.leftovers {
            case .idle, .loading:
                SkeletonRows(count: 3)
            case .failed(let message):
                line(message)
            case .loaded(let items):
                if let result = cleanup.leftoverResult {
                    HStack {
                        line("Moved \(result.count.formatted()) items, \(Self.bytes(Int64(result.bytes))), to the Trash.")
                        Button("Undo", action: undo).padding(.trailing, Metrics.spacingL)
                    }
                } else if items.isEmpty {
                    line("No test browsers, npx installs, or old Claude Code versions on this Mac.")
                } else {
                    let sorted = items.sorted { $0.bytes > $1.bytes }
                    ForEach(showsAll ? sorted : Array(sorted.prefix(Self.limit))) { LeftoverRow(cleanup: cleanup, item: $0) }
                    if items.count > Self.limit {
                        Button(showsAll ? "Show Fewer" : "Show All \(items.count)") { showsAll.toggle() }
                            .buttonStyle(.link)
                            .prose(12)
                            .cardRow()
                    }
                }
            }
        }
        .task {
            await cleanup.scanLeftovers()
        }
        .confirmationDialog(
            "Move \(cleanup.selectedLeftovers.count) items to the Trash?",
            isPresented: $isConfirming,
            titleVisibility: .visible
        ) {
            Button("Move to Trash", role: .destructive, action: remove)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Tools download what they need again the next time they run. Removed browsers stop appearing as apps, though Notifications may list them until you log out.")
        }
    }

    private var note: String? {
        let bytes = cleanup.selectedLeftovers.reduce(Int64(0)) { $0 + $1.bytes }
        return bytes > 0 ? "\(Self.bytes(bytes)) selected" : nil
    }

    private func line(_ text: String) -> some View {
        Text(text).prose(13).foregroundStyle(Palette.inkSecondary).cardRow()
    }

    static func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .file, spellsOutZero: false))
    }

    private func remove() {
        Task { await cleanup.removeLeftovers() }
    }

    private func undo() {
        Task { await cleanup.undoLeftovers() }
    }
}

private struct LeftoverRow: View {
    let cleanup: CleanupStore
    let item: LeftoverItem

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            Toggle(item.title, isOn: Binding { cleanup.isSelected(item) } set: { _ in cleanup.toggle(item) })
                .toggleStyle(.checkbox)
                .labelsHidden()
            RowLabel(title: item.title, detail: "\(item.kind.title) · \(item.detail)")
            RowValue(text: CleanupLeftoversCard.bytes(item.bytes))
        }
        .cardRow(vertical: 8)
        .contentShape(.rect)
        .onTapGesture { cleanup.toggle(item) }
        .help(item.kind.explanation)
    }
}
