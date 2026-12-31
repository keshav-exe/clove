import SwiftUI

/// Every skill as a checklist, to fill a group without leaving it.
struct GroupMembersPicker: View {
    @Environment(AppModel.self) private var model
    let group: String

    @State private var query = ""
    @FocusState private var isSearching: Bool

    var body: some View {
        let results = SkillSearch.library(catalog: model.catalog, query: query, userTags: model.userTags, filter: .all)

        VStack(spacing: 0) {
            LibrarySearchField(text: $query, prompt: "Find a skill")
                .focused($isSearching)
                .padding(10)
            Divider()
            if results.isEmpty {
                Text("No skills match “\(query)”.")
                    .prose(12)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(results) { entry in
                            GroupMemberRow(entry: entry, group: group)
                        }
                    }
                    .padding(6)
                }
            }
        }
        .frame(width: 300, height: 340)
        .onAppear { isSearching = true }
    }
}

private struct GroupMemberRow: View {
    @Environment(AppModel.self) private var model
    let entry: CatalogEntry
    let group: String

    @State private var isHovered = false

    var body: some View {
        let isMember = model.tags(for: entry).contains { $0.localizedStandardCompare(group) == .orderedSame }
        // A group named in SKILL.md is the file's to change.
        let isFixed = isMember && !model.isUserTag(group, for: entry)

        Button {
            if isMember {
                for skill in entry.copies { model.removeTag(group, from: skill) }
            } else {
                model.addSkillToGroup(entry.primary, group: group)
            }
        } label: {
            HStack(spacing: Metrics.spacingS) {
                Image(systemName: isMember ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isMember ? Palette.accent : Palette.inkTertiary)
                Text(entry.displayName)
                    .prose(13)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isHovered ? Palette.ink.opacity(0.05) : .clear, in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isFixed)
        .onHover { isHovered = $0 }
        .help(isFixed ? "Its SKILL.md puts it in this group" : entry.summary)
        .accessibilityAddTraits(isMember ? .isSelected : [])
    }
}
