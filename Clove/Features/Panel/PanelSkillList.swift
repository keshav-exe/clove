import SwiftUI

struct PanelSkillList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    @State private var edges = SoftEdges()

    var body: some View {
        if model.skills.isEmpty, model.isScanning || !model.didScan {
            LoadingState(title: "Looking for skills…")
        } else if model.skills.isEmpty {
            PanelBlockEmpty(
                symbol: "square.stack.3d.up", title: "No skills yet",
                actionTitle: "Find Skills"
            ) {
                openInClove(model, .discover, closePanel: closePanel)
            }
        } else if model.visibleSkills.isEmpty {
            if model.query.isEmpty {
                PanelBlockEmpty(symbol: "folder", title: "Nothing in this group",
                                actionTitle: "Show All Skills", action: model.clearTagFilter)
            } else {
                PanelBlockEmpty(symbol: "magnifyingglass", title: "No matches",
                                actionTitle: "Clear Search", action: model.clearQuery)
            }
        } else {
            PanelSkillTable(
                rows: PanelTableRow.rows(from: model.sections),
                selectedIDs: model.selectedIDs,
                focusID: model.selectionFocusID,
                model: model,
                onScroll: { edges = $0 }
            )
            .softEdges(edges)
        }
    }
}
