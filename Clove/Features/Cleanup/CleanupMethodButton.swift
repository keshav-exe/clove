import SwiftUI

/// Plain answers to "why is this on the list?", behind a question mark.
struct CleanupMethodButton: View {
    let report: AgentUsageScanner.Report
    let window: CleanupWindow
    @State private var isShowing = false

    var body: some View {
        Button("How Clove decides", systemImage: "questionmark.circle") { isShowing = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .foregroundStyle(Palette.inkSecondary)
            .help("How Clove decides")
            .popover(isPresented: $isShowing, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: Metrics.spacingM) {
                    Text("How Clove decides").prose(13, .semibold)
                    Text(historyLine)
                    Text("Lists skills, commands, and subagents no session used in the last \(window.phrase). Anything added or edited since then is left alone.")
                    Text("Never lists plugin, built-in, or project items. They belong to something else.")
                    Text("Moves files to the Trash. Undo right after, or put them back from the Trash later.")
                }
                .prose(12)
                .padding(Metrics.spacingL)
                .frame(width: 320)
            }
    }

    private var historyLine: String {
        let sessions = report.transcriptCount.formatted()
        guard let start = report.historyStart else {
            return "Reads \(sessions) Claude Code, Codex, and Cursor sessions on this Mac."
        }
        let since = start.formatted(.dateTime.month(.abbreviated).day().year())
        return "Reads \(sessions) Claude Code, Codex, and Cursor sessions on this Mac, back to \(since). Nothing leaves your Mac."
    }
}
