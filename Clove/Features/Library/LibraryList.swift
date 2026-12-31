import SwiftUI

/// The Skills page: search and location at the top, groups, then the skills.
/// Picking a location or a group narrows the list in place.
struct LibraryList: View {
    @Environment(AppModel.self) private var model

    @State private var naming: GroupNaming?
    @State private var deletingGroup: String?
    @State private var isAddingSkills = false
    @FocusState private var isSearching: Bool

    var body: some View {
        @Bindable var model = model

        let results = model.libraryResults

        ListPage(selection: $model.librarySelection, order: results.map(\.id)) {
            PageHeader(
                title: "Skills",
                summary: "Everything your agents know how to do, in one place. Return copies a skill's reference, or drag one into a prompt."
            )

            if !model.catalog.isEmpty {
                HStack(spacing: Metrics.spacingS) {
                    LibrarySearchField(text: $model.libraryQuery, prompt: "Search names, descriptions, and groups")
                        .focused($isSearching)
                    // A group already mixes locations, so the menu steps aside for it.
                    if currentGroup == nil {
                        LibraryLocationMenu()
                    }
                }

                // Results come first while searching.
                if model.libraryQuery.isEmpty {
                    LibraryGroups(naming: $naming, deleting: $deletingGroup)
                }

                Card(title: model.libraryFilter.title, note: results.count.formatted()) {
                    listActions
                } content: {
                    if results.isEmpty {
                        emptyList
                    } else {
                        ForEach(results) { entry in
                            SelectableRow(id: entry.id, selection: $model.librarySelection) {
                                LibraryRow(entry: entry) { naming = .createWith(entry.primary) }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Skills")
        .overlay {
            if model.catalog.isEmpty {
                if model.didScan {
                    EmptySkillsView(mode: .noSkills, onRefresh: refresh)
                } else if model.isScanning {
                    LoadingState(title: "Looking for skills…")
                }
            }
        }
        .background {
            Button("Search Skills") { isSearching = true }
                .keyboardShortcut("f")
                .opacity(0)
                .accessibilityHidden(true)
        }
        .toolbar {
            // One group: separate items left empty glass capsules behind
            // when the column switched to another section.
            ToolbarItemGroup {
                Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                    .disabled(model.isScanning)
                    .help("Rescan your skill folders")

                if !model.manager.lockEntries.isEmpty {
                    LibraryUpdatesButton()
                }
            }
        }
        .onKeyPress(.return) {
            guard let skill = model.librarySelectedSkill else { return .ignored }
            model.copyReference(skill)
            return .handled
        }
        .groupNaming($naming)
        .confirmationDialog(
            "Delete the group “\(deletingGroup ?? "")”?",
            isPresented: Binding { deletingGroup != nil } set: { if !$0 { deletingGroup = nil } },
            titleVisibility: .visible,
            presenting: deletingGroup
        ) { group in
            Button("Delete Group", role: .destructive) { model.deleteGroup(group) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The skills in it stay where they are.")
        }
    }

    private var currentGroup: String? {
        if case .tag(let group) = model.libraryFilter { group } else { nil }
    }

    /// What you can do with the list as it's narrowed now.
    @ViewBuilder
    private var listActions: some View {
        HStack(spacing: Metrics.spacingM) {
            if let group = currentGroup {
                Button("Add Skills", systemImage: "plus") { isAddingSkills = true }
                    .help("Choose which skills are in \(group)")
                    .popover(isPresented: $isAddingSkills, arrowEdge: .bottom) {
                        GroupMembersPicker(group: group)
                            .environment(model)
                    }
                Button("Copy Group", systemImage: "doc.on.doc") { model.copyGroup(group) }
                    .disabled(model.skills(inGroup: group).isEmpty)
                    .help("Copy every reference in this group")
            }
            if model.libraryFilter != .all {
                Button("Show All") { model.libraryFilter = .all }
                    .help("Go back to every skill")
            }
        }
        .buttonStyle(.link)
        .prose(12)
    }

    private var emptyList: some View {
        Group {
            if !model.libraryQuery.isEmpty {
                Text("No skills match “\(model.libraryQuery)”.")
            } else if currentGroup != nil {
                Text("Nothing in this group yet. Choose Add Skills, or drag a skill onto the group.")
            } else {
                Text("No skills here.")
            }
        }
        .prose(13)
        .foregroundStyle(Palette.inkSecondary)
        .cardRow()
    }

    private func refresh() {
        Task { await model.refresh() }
    }
}
