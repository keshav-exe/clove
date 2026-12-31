import SwiftUI

/// What the unused skills cost, how far back to look, and the button that
/// clears them.
struct CleanupCallout: View {
    let candidates: [CleanupCandidate]
    let selected: [CleanupCandidate]
    @Binding var window: CleanupWindow
    let isRemoving: Bool
    let remove: () -> Void

    var body: some View {
        let tokens = selected.reduce(0) { $0 + $1.tokens }
        Card {
            HStack(spacing: Metrics.spacingL) {
                Headline(
                    value: "\(tokens.formatted()) tokens",
                    detail: "loaded in every session for the \(selected.count) of \(candidates.count) selected below."
                )
                if isRemoving { Loader() }
                Button("Move \(selected.count) to Trash", action: remove)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(selected.isEmpty || isRemoving)
                    .help("Undo puts them back")
            }
            .cardRow(vertical: Metrics.spacingL)
            CleanupWindowRow(window: $window)
        }
    }
}

struct CleanupWindowRow: View {
    @Binding var window: CleanupWindow

    var body: some View {
        HStack {
            Text("Not used in").prose(13).foregroundStyle(Palette.inkSecondary)
            Spacer()
            Picker("Not used in", selection: $window) {
                ForEach(CleanupWindow.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .cardRow()
    }
}
