import SwiftUI

/// The picked skill: what it does, its group, and the two things Return does.
struct PanelFooter: View {
    @Environment(AppModel.self) private var model

    private var groups: [String] {
        // Filtered to a group, the bar above the list already has these.
        guard model.activeTag == nil, let skill = model.selectedSkill else { return [] }
        return model.tags(for: skill)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.islandGap) {
            if model.selectedSkills.count > 1 {
                line("\(model.selectedSkills.count) selected")
            } else if let summary = model.selectedSkill?.summary, !summary.isEmpty {
                line(summary)
            }
            HStack(spacing: Metrics.spacingM) {
                PanelShortcutHints()
                Spacer(minLength: Metrics.spacingS)
                if !groups.isEmpty { groupActions }
            }
        }
        .islandPadding()
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .prose(11.5)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    private var groupActions: some View {
        HStack(spacing: Metrics.spacingS) {
            if groups.count == 1, let group = groups.first {
                HStack(spacing: 5) {
                    Image(systemName: "folder").accessibilityHidden(true)
                    Text(group).lineLimit(1)
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                pinButton(for: group)
                copyButton(for: group)
            } else {
                Menu {
                    ForEach(groups, id: \.self) { group in
                        Section(group) {
                            Button("Copy Group", systemImage: "doc.on.doc") {
                                model.copyGroup(group)
                            }
                            Button(model.isGroupPinned(group) ? "Unpin" : "Pin", systemImage: "pin") {
                                model.togglePinGroup(group)
                            }
                            Button("Filter", systemImage: "line.3.horizontal.decrease") {
                                model.toggleTagFilter(group)
                            }
                        }
                    }
                } label: {
                    Label("\(groups.count) groups", systemImage: "folder")
                        .font(.system(size: 11))
                }
                .menuStyle(.borderlessButton)
                .foregroundStyle(.secondary)
                .fixedSize()
            }
        }
    }

    private func pinButton(for group: String) -> some View {
        Button(model.isGroupPinned(group) ? "Unpin" : "Pin", systemImage: model.isGroupPinned(group) ? "pin.fill" : "pin") {
            model.togglePinGroup(group)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(model.isGroupPinned(group) ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.secondary))
        .help(model.isGroupPinned(group) ? "Remove from pinned groups" : "Pin to quick access panel")
    }

    private func copyButton(for group: String) -> some View {
        Button("Copy Group", systemImage: "doc.on.doc") {
            model.copyGroup(group)
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 11))
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .disabled(model.skills(inGroup: group).isEmpty)
        .help("Copy every skill reference in this group (⌘⇧C)")
    }
}
