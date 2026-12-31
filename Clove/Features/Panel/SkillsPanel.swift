import SwiftUI

struct SkillsPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: PanelFocus?

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(focus: $focus)
            line

            if model.activeTag != nil {
                PanelFilterPill()
                line
            }

            if !model.pinnedGroups.isEmpty {
                PanelPinnedGroups()
                line
            }

            PanelSkillList()
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Keys and actions for a skill, so only with skills to use them on.
            if !model.visibleSkills.isEmpty {
                line
                PanelFooter()
            }
        }
        .task {
            await model.startIfNeeded()
            focus = .search
        }
        .onChange(of: model.query) {
            model.ensureSelectionVisible()
        }
        .onChange(of: model.activeTag) {
            model.ensureSelectionVisible()
        }
        .onChange(of: model.displayTick) {
            focus = .search
        }
        .onChange(of: focus) {
            model.activeFocus = focus
        }
        .onChange(of: model.focusTick) {
            focus = model.focusTarget
        }
        .animation(Motion.selection(reduceMotion), value: model.activeTag)
        .defaultFocus($focus, .search)
    }

    private var line: some View {
        IslandHairline().padding(.horizontal, Metrics.islandInset)
    }
}

#Preview {
    SkillsPanel()
        .environment(AppModel.preview)
        .frame(width: Metrics.panelWidth, height: Metrics.panelHeight)
}
