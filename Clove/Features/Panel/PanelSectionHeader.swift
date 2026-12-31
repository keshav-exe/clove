import SwiftUI

struct PanelSectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: Metrics.spacingXS) {
            Text(title)
                .prose(11, .semibold)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text("\(count)")
                .prose(11)
                .monospacedDigit()
                .foregroundStyle(.tertiary)

            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 2)
        .accessibilityAddTraits(.isHeader)
    }
}
