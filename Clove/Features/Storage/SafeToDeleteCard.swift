import SwiftUI

/// Leftover data you can remove without worrying, each with what it is and
/// what happens after. Everything goes to the Trash, so it can come back.
struct SafeToDeleteCard: View {
    let storage: StorageStore

    var body: some View {
        let findings = storage.reviewableFindings
        let total = findings.filter { $0.spot.safety == .rebuilt }.reduce(Int64(0)) { $0 + $1.bytes }

        Card(title: "Safe to clear", note: total > 0 ? StorageFormat.gb(total) : nil) {
            if storage.tempFindings.isLoading {
                Loader()
            } else {
                Button("Look Again") { Task { await storage.scanTemp() } }
                    .buttonStyle(.link)
            }
        } content: {
            if findings.isEmpty {
                Text(storage.tempFindings.errorMessage ?? (storage.tempFindings.value == nil ? "Checking for leftover files…" : "No leftover files right now."))
                    .prose(13)
                    .foregroundStyle(Palette.inkSecondary)
                    .cardRow()
            }
            ForEach(findings) { SafeToDeleteRow(storage: storage, finding: $0) }
        }
    }
}

private struct SafeToDeleteRow: View {
    let storage: StorageStore
    let finding: TempFinding
    @State private var isConfirming = false

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            RowLabel(title: finding.spot.title, detail: finding.spot.what, wraps: true)
                .help(finding.spot.after)
            RowValue(text: StorageFormat.gb(finding.bytes))
            if storage.clearingSpot == finding.id {
                Loader().frame(width: 64)
            } else {
                Button(finding.spot.safety == .rebuilt ? "Clear…" : "Review…") { isConfirming = true }
                    .controlSize(.small)
                    .disabled(storage.clearingSpot != nil || storage.isBusy)
                    .frame(width: 64, alignment: .trailing)
            }
        }
        .cardRow()
        .contextMenu { Button("Show in Finder", systemImage: "folder", action: reveal) }
        .confirmationDialog("Move \(finding.spot.title.lowercased()) to the Trash?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { Task { await storage.clear(finding) } }
            Button("Show in Finder", action: reveal)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(finding.targets.count) item\(finding.targets.count == 1 ? "" : "s"), \(StorageFormat.gb(finding.bytes)). \(finding.spot.after) You can put \(finding.targets.count == 1 ? "it" : "them") back from Recently cleared.")
        }
    }

    private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting(finding.targets.prefix(20).map(\.url))
    }
}
