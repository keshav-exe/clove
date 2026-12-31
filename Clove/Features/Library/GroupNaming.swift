import SwiftUI

/// What the group name prompt is for.
enum GroupNaming: Hashable {
    case create
    /// Creates a group with this skill already in it.
    case createWith(Skill)
    case rename(String)
}

extension View {
    /// Asks for a group's name, then creates or renames it.
    func groupNaming(_ request: Binding<GroupNaming?>) -> some View {
        modifier(GroupNamingPrompt(request: request))
    }
}

private struct GroupNamingPrompt: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var request: GroupNaming?
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, request in
                if case .rename(let current) = request { name = current } else if request != nil { name = "" }
            }
            .alert(title, isPresented: isPresented, presenting: request) { request in
                TextField("Group name", text: $name)
                Button(confirmLabel(request)) { confirm(request) }
                Button("Cancel", role: .cancel) {}
            } message: { request in
                if case .create = request {
                    Text("Skills in a group can be copied together, in one go.")
                }
            }
    }

    private var isPresented: Binding<Bool> {
        Binding { request != nil } set: { if !$0 { request = nil } }
    }

    private var title: String {
        if case .rename(let current) = request { "Rename “\(current)”" } else { "New Group" }
    }

    private func confirmLabel(_ request: GroupNaming) -> String {
        if case .rename = request { "Rename" } else { "Create" }
    }

    private func confirm(_ request: GroupNaming) {
        let chosen = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !chosen.isEmpty else { return }
        switch request {
        case .create:
            model.createGroup(named: chosen)
            model.libraryQuery = ""
            model.show(.library(.tag(chosen)))
        case .createWith(let skill):
            model.addSkillToGroup(skill, group: chosen)
        case .rename(let current):
            let isTaken = model.allGroups.contains {
                $0.localizedStandardCompare(chosen) == .orderedSame && $0.localizedStandardCompare(current) != .orderedSame
            }
            if isTaken {
                model.manager.failure = ManagerFailure(title: "There's already a group called “\(chosen)”", message: "Pick another name, or add the skills to that group.")
            } else {
                model.renameGroup(from: current, to: chosen)
            }
        }
    }
}
