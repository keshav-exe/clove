import SwiftUI

/// A skill in two lines: its name and what it does, with where it lives on the right.
struct LibraryRow: View {
    @Environment(AppModel.self) private var model
    let entry: CatalogEntry
    let addToNewGroup: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.spacingL) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Metrics.spacingXS) {
                    Text(entry.displayName)
                        .prose(13, .medium)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if model.manager.hasUpdate(entry.primary.directoryName) {
                        Image(systemName: "arrow.down.circle.fill")
                            .foregroundStyle(Palette.accent)
                            .imageScale(.small)
                            .accessibilityLabel("Update available")
                            .help("A newer version is on GitHub")
                    }
                }

                Text(entry.summary.isEmpty ? "No description" : entry.summary)
                    .prose(12)
                    .foregroundStyle(entry.summary.isEmpty ? Palette.inkTertiary : Palette.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(places)
                .metaLabel()
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .fixedSize()
                .help(entry.sourceBadges.map(\.title).formatted(.list(type: .and)))
        }
        .skillDraggable(entry.primary)
        .contextMenu {
            SkillActionButtons(skill: entry.primary)
            Divider()
            Menu("Add to Group", systemImage: "folder.badge.plus") {
                let groups = GroupSuggestion.matching(query: "", assigned: model.tags(for: entry), available: model.allGroups)
                ForEach(groups) { group in
                    Button(group.name) { model.addSkillToGroup(entry.primary, group: group.name) }
                }
                if !groups.isEmpty { Divider() }
                Button("New Group…", action: addToNewGroup)
            }
        }
    }

    /// "Claude Code", or "Claude Code +2" when it's in several.
    private var places: String {
        let titles = entry.sourceBadges.map(\.title)
        guard let first = titles.first else { return "" }
        return titles.count > 1 ? "\(first) +\(titles.count - 1)" : first
    }
}
