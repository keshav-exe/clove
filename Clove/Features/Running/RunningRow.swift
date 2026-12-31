import SwiftUI

struct RunningRow: View {
    let process: RunningProcess
    let isStopping: Bool

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            Image(systemName: process.kind.symbolName)
                .font(.system(size: 12))
                .foregroundStyle(isStopping ? Palette.Vivid.orange : Palette.mint)
                .frame(width: 22)
                .accessibilityLabel(isStopping ? "Stopping" : "Running")
            Text(process.name).prose(13, .medium).foregroundStyle(Palette.ink).lineLimit(1)
            if let project = process.folder?.lastPathComponent ?? process.owner?.name ?? process.startedBy {
                Text(project).prose(12).foregroundStyle(Palette.inkSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if !process.ports.isEmpty {
                Text(process.ports.map { ":\($0)" }.joined(separator: " "))
                    .prose(12).monospacedDigit().foregroundStyle(Palette.inkSecondary)
            }
            RowValue(text: process.memoryBytes.formatted(.byteCount(style: .memory)), width: 76)
        }
    }
}
