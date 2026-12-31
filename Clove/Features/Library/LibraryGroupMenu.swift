import SwiftUI

/// Everything you can do to a group, for its context menu and its ellipsis button.
struct LibraryGroupMenu: View {
    @Environment(AppModel.self) private var model
    let group: String
    let rename: () -> Void
    let delete: () -> Void

    var body: some View {
        Button("Copy Group", systemImage: "doc.on.doc", action: copy)
            .disabled(model.skills(inGroup: group).isEmpty)
        Button(
            model.isGroupPinned(group) ? "Unpin from Panel" : "Pin to Panel",
            systemImage: "pin",
            action: togglePin
        )
        Divider()
        if model.isGroupEditable(group) {
            Button("Rename…", systemImage: "pencil", action: rename)
            Button("Delete Group…", systemImage: "trash", role: .destructive, action: delete)
        } else {
            Text("Set by its skills' own SKILL.md")
        }
    }

    private func copy() {
        model.copyGroup(group)
    }

    private func togglePin() {
        model.togglePinGroup(group)
    }
}
