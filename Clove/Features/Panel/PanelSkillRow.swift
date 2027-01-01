import AppKit
import SwiftUI

struct PanelSkillRow: View {
    @Environment(AppModel.self) private var model
    let entry: CatalogEntry

    private var skill: Skill { entry.primary }

    var body: some View {
        HStack(spacing: Metrics.spacingS) {
            Text(entry.displayName)
                .display(13)
                .layoutPriority(1)
            Spacer(minLength: 0)
            places
            if model.isSelected(skill) {
                KeyHint(symbol: "↩")
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture(perform: handleTap)
        .skillDraggable(skill)
        .help(entry.summary.isEmpty ? entry.reference : entry.summary)
        .contextMenu {
            SkillActionButtons(skill: skill)
        }
    }

    /// How many places it lives in, or which plugin or project it came
    /// from. The section it's listed under already says the rest.
    @ViewBuilder
    private var places: some View {
        let badges = entry.sourceBadges
        if badges.count > 1 {
            HStack(spacing: 4) {
                Image(systemName: "folder")
                Text("\(badges.count)")
            }
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .help(badges.map(\.title).joined(separator: ", "))
            .accessibilityElement()
            .accessibilityLabel(badges.map(\.title).joined(separator: ", "))
        } else if let badge = badges.first, badge.detail != nil {
            Text(badge.title)
                .prose(11)
                .foregroundStyle(.tertiary)
        }
    }

    private func handleTap() {
        model.select(skill, modifiers: NSEvent.modifierFlags)
    }
}
