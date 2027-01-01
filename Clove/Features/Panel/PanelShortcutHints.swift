import SwiftUI

/// What Return does, as keys and pictures. Arrows and Tab work the way they do everywhere.
struct PanelShortcutHints: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            hint("↩", symbol: "text.insert", help: "Insert")
            hint("⌥↩", symbol: "doc.on.doc", help: "Copy")
        }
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

    private func hint(_ key: String, symbol: String, help: String) -> some View {
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.85))
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 17)
                .background(.primary.opacity(0.1), in: .rect(cornerRadius: 4, style: .continuous))
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .contentShape(.rect)
        .help(help)
        .accessibilityHidden(true)
    }
}
