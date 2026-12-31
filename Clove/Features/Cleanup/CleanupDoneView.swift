import SwiftUI

struct CleanupDoneView: View {
    let result: CleanupStore.Result
    let undo: () -> Void
    let dismiss: () -> Void

    var body: some View {
        Card {
            HStack(spacing: Metrics.spacingS) {
                Headline(
                    value: "\(result.tokens.formatted()) tokens back",
                    detail: "in every agent session. \(result.count) skill\(result.count == 1 ? " is" : "s are") in the Trash."
                )
                Button("Undo", action: undo).keyboardShortcut("z")
                Button("Done", action: dismiss)
            }
            .cardRow(vertical: Metrics.spacingL)
        }
    }
}
