import SwiftUI

/// The groups on the Skills page. Picking one shows its skills below; dropping
/// a skill on one adds it.
struct LibraryGroups: View {
    @Environment(AppModel.self) private var model
    @Binding var naming: GroupNaming?
    @Binding var deleting: String?

    @State private var showsAll = false

    /// Two rows at the page's full width.
    private static let limit = 8

    var body: some View {
        let groups = ordered
        let shown = isExpanded(groups) ? groups : Array(groups.prefix(Self.limit))

        Card(title: "Groups", note: groups.isEmpty ? nil : groups.count.formatted()) {
            HStack(spacing: Metrics.spacingM) {
                if groups.count > Self.limit {
                    Button(isExpanded(groups) ? "Show Fewer" : "Show All") { showsAll = !isExpanded(groups) }
                        .buttonStyle(.link)
                        .prose(12)
                        .disabled(isSelectionHidden(groups))
                }
                Button("New Group", systemImage: "plus") { naming = .create }
                    .buttonStyle(.link)
                    .prose(12)
            }
        } content: {
            if groups.isEmpty {
                Text("Put skills you use together in a group, then copy them all in one go.")
                    .prose(13)
                    .foregroundStyle(Palette.inkSecondary)
                    .cardRow()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 4)], alignment: .leading, spacing: 4) {
                    ForEach(shown, id: \.self) { group in
                        LibraryGroupCard(
                            group: group,
                            rename: { naming = .rename(group) },
                            delete: { deleting = group }
                        )
                    }
                }
                .padding(6)
            }
        }
    }

    /// Pinned ones first, the way the panel has them.
    private var ordered: [String] {
        let all = model.allGroups
        return all.filter(model.isGroupPinned) + all.filter { !model.isGroupPinned($0) }
    }

    private func isExpanded(_ groups: [String]) -> Bool {
        showsAll || isSelectionHidden(groups)
    }

    /// A link into a group past the fold opens the whole list, so it's in view.
    private func isSelectionHidden(_ groups: [String]) -> Bool {
        guard case .tag(let current) = model.libraryFilter else { return false }
        return groups.dropFirst(Self.limit).contains { $0.localizedStandardCompare(current) == .orderedSame }
    }
}

private struct LibraryGroupCard: View {
    @Environment(AppModel.self) private var model
    let group: String
    let rename: () -> Void
    let delete: () -> Void

    @State private var isHovered = false
    @State private var isTargeted = false

    private var isSelected: Bool { model.isShowingGroup(group) }

    var body: some View {
        let count = model.count(of: .tag(group))

        Button(action: toggle) {
            HStack(spacing: 10) {
                Image(systemName: isSelected ? "folder.fill" : "folder")
                    .font(.system(size: 14))
                    .foregroundStyle(isSelected ? Palette.accent : Palette.inkSecondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(group)
                        .prose(13, .medium)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(count == 1 ? "1 skill" : "\(count) skills")
                        .metaLabel()
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer(minLength: 22)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(fill, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .help(isSelected ? "Show all skills" : "Show the skills in \(group)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .overlay(alignment: .trailing) {
            // Beside the button, not in it, so each gets its own click.
            if isHovered || isSelected {
                Menu("Group Options", systemImage: "ellipsis") { menu }
                    .labelStyle(.iconOnly)
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize()
                    .padding(.trailing, 12)
            } else if model.isGroupPinned(group) {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.trailing, 12)
                    .accessibilityLabel("Pinned to the panel")
            }
        }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .contextMenu { menu }
        .dropDestination(for: String.self) { references, _ in
            let dropped = model.catalog.filter { references.contains($0.reference) }
            for entry in dropped { model.addSkillToGroup(entry.primary, group: group) }
            return !dropped.isEmpty
        } isTargeted: { isTargeted = $0 }
    }

    private var menu: some View {
        LibraryGroupMenu(group: group, rename: rename, delete: delete)
    }

    private var fill: Color {
        if isTargeted { return Palette.accent.opacity(0.22) }
        if isSelected { return Palette.accent.opacity(0.14) }
        if isHovered { return Palette.ink.opacity(0.04) }
        return .clear
    }

    private func toggle() {
        model.libraryFilter = isSelected ? .all : .tag(group)
    }
}
