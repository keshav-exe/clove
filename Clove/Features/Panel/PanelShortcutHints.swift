import SwiftUI

struct PanelShortcutHints: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            hint(keys: ["↑↓"], label: "move")
            hint(keys: ["↩"], label: "insert")
            hint(keys: ["⌥↩"], label: "copy")

            if !model.pinnedGroups.isEmpty {
                hint(keys: ["⇥"], label: "groups")
            }

            Spacer(minLength: 0)

            if model.selectedSkills.count > 1 {
                Text("\(model.selectedSkills.count) selected")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
        .islandPadding()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        var parts = ["Arrow keys move", "Return inserts", "Option Return copies"]
        if !model.pinnedGroups.isEmpty {
            parts.append("Tab cycles pinned groups")
        }
        if model.selectedSkill.map({ !model.tags(for: $0).isEmpty }) == true || model.activeTag != nil {
            parts.append("Command Shift C copies the group")
        }
        return parts.joined(separator: ", ")
    }

    private func hint(keys: [String], label: String) -> some View {
        HStack(spacing: 5) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.85))
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .frame(minWidth: 18, minHeight: 17)
                    .background(.primary.opacity(0.1), in: .rect(cornerRadius: 4, style: .continuous))
            }

            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityHidden(true)
    }
}
