import SwiftUI

/// The other things agents leave behind: old sessions and extra worktrees.
struct CleanupMoreCard: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirming = false

    private var cleanup: CleanupStore { model.cleanup }

    var body: some View {
        let all = cleanup.usage.value?.transcripts ?? []
        let old = cleanup.oldTranscripts
        let oldBytes = old.reduce(0) { $0 + $1.size }

        Card(title: "Also left behind") {
            HStack(spacing: Metrics.spacingM) {
                if let result = cleanup.historyResult {
                    RowSymbol("clock.arrow.circlepath")
                    RowLabel(title: "Agent history", detail: "Moved \(result.count.formatted()) sessions, \(Self.bytes(result.bytes)), to the Trash.")
                    Button("Undo", action: undo)
                } else {
                    RowSymbol("clock.arrow.circlepath")
                    RowLabel(title: "Agent history", detail: summary(all: all, old: old, oldBytes: oldBytes), wraps: true)
                    if cleanup.isClearingHistory { Loader() }
                    if !old.isEmpty {
                        Button("Clear…") { isConfirming = true }
                            .disabled(cleanup.isClearingHistory)
                    }
                }
            }
            .cardRow()

            HStack(spacing: Metrics.spacingM) {
                RowSymbol("arrow.triangle.branch")
                RowLabel(title: "Worktrees", detail: worktreeSummary, wraps: true)
                Button("Review") { model.show(.worktrees) }
            }
            .cardRow()
        }
        .task {
            await model.worktrees.scanIfNeeded(projectContainers: model.settings.scanConfiguration.projectRoots)
        }
        .confirmationDialog(
            "Move \(old.count.formatted()) sessions to the Trash?",
            isPresented: $isConfirming,
            titleVisibility: .visible
        ) {
            Button("Move to Trash", role: .destructive, action: clear)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You won't be able to resume these sessions. Clove keeps its record of which skills you used.")
        }
    }

    private var worktreeSummary: String {
        let store = model.worktrees
        guard store.repositories.value != nil else { return "Looking through your projects…" }
        let safe = store.safe
        if store.linked.isEmpty { return "None" }
        if safe.isEmpty { return "\(store.linked.count), all with work in them" }
        return "\(safe.count) of \(store.linked.count) can go · \(Self.bytes(Int(safe.reduce(0) { $0 + $1.bytes })))"
    }

    private func summary(all: [TranscriptFile], old: [TranscriptFile], oldBytes: Int) -> String {
        let total = all.reduce(0) { $0 + $1.size }
        let base = Self.bytes(total)
        guard !old.isEmpty else { return base + ", none older than \(cleanup.window.phrase)" }
        return base + ", \(Self.bytes(oldBytes)) older than \(cleanup.window.phrase)"
    }

    private static func bytes(_ count: Int) -> String {
        Int64(count).formatted(.byteCount(style: .file))
    }

    private func clear() {
        Task { await cleanup.clearOldHistory() }
    }

    private func undo() {
        Task { await cleanup.undoHistory() }
    }
}
