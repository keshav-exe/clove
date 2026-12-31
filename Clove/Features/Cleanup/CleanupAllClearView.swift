import SwiftUI

/// Shown in place of the callout when nothing is idle for the chosen window.
struct CleanupAllClearView: View {
    let skillCount: Int
    @Binding var window: CleanupWindow

    var body: some View {
        Card {
            Headline(
                value: "Nothing unused",
                detail: "Your agents used all \(skillCount) skills, and every command and subagent, in the last \(window.phrase)."
            )
            .cardRow(vertical: Metrics.spacingL)
            CleanupWindowRow(window: $window)
        }
    }
}
