import AppKit
import SwiftUI

struct PanelSkillRow: View {
    @Environment(AppModel.self) private var model
    let entry: CatalogEntry

    private var skill: Skill { entry.primary }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: Metrics.spacingS) {
                Text(entry.displayName)
                    .display(13)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if let places {
                    Text(places)
                        .prose(11)
                        .foregroundStyle(.secondary)
                }
                if model.isSelected(skill) {
                    KeyHint(symbol: "↩")
                }
            }
            .frame(height: 16)

            if !entry.summary.isEmpty {
                Text(entry.summary)
                    .prose(11.5)
                    .foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
        .onTapGesture(perform: handleTap)
        .skillDraggable(skill)
        .help("\(entry.reference). Return types it into the prompt you came from.")
        .contextMenu {
            SkillActionButtons(skill: skill)
        }
    }

    /// Where else it lives, or which plugin or project it came from. The
    /// section it's listed under already says the rest.
    private var places: String? {
        let badges = entry.sourceBadges
        guard badges.count > 1 || badges.first?.detail != nil else { return nil }
        return badges.map(\.title).joined(separator: ", ")
    }

    private func handleTap() {
        model.select(skill, modifiers: NSEvent.modifierFlags)
    }
}
