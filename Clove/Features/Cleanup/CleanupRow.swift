import SwiftUI

/// One unused skill. The whole row toggles whether it gets removed.
struct CleanupRow: View {
    let candidate: CleanupCandidate
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            Toggle(candidate.displayName, isOn: Binding { isSelected } set: { _ in toggle() })
                .toggleStyle(.checkbox)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Metrics.spacingS) {
                    Text(candidate.displayName).prose(13, .medium).foregroundStyle(Palette.ink)
                    if case .command = candidate.item { Badge(text: candidate.kindTitle) }
                }
                LastUsedText(date: candidate.lastUsed).prose(12).foregroundStyle(Palette.inkSecondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            RowValue(text: "\(candidate.tokens.formatted()) tokens", width: 90)
        }
        .cardRow(vertical: 8)
        .contentShape(.rect)
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityLabel("\(candidate.kindTitle) \(candidate.displayName)")
        .accessibilityValue(isSelected ? "Will be removed" : "Kept")
        .accessibilityAction(.default, toggle)
    }
}
