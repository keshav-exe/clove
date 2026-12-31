import SwiftUI

struct LibrarySidebar: View {
    @Environment(AppModel.self) private var model
    @State private var naming: GroupNaming?
    // Collapsed sections stay collapsed across launches.
    @AppStorage("sidebar.mac") private var showsMac = true
    @AppStorage("sidebar.skills") private var showsSkills = true

    var body: some View {
        @Bindable var model = model

        List(selection: $model.sidebarSelection) {
            Section {
                Label("Home", systemImage: "house")
                    .tag(SidebarItem.home)
            }

            // The machine itself: what's running, what's on the disk, what's left behind.
            Section("This Mac", isExpanded: $showsMac) {
                RunningSidebarRow()
                Label("Health", systemImage: "heart.text.square")
                    .tag(SidebarItem.health)
                StorageSidebarRow()
                Label("Explore Disk", systemImage: "chart.pie")
                    .tag(SidebarItem.explorer)
                Label("Clean", systemImage: "sparkles")
                    .tag(SidebarItem.clean)
                Label("Apps", systemImage: "app.badge")
                    .tag(SidebarItem.apps)
                Label("Optimize", systemImage: "gauge.with.dots.needle.67percent")
                    .tag(SidebarItem.optimize)
                WorktreesSidebarRow()
            }

            // Everything about skills in one place, cleanup included: it's skills it cleans up.
            Section("Skills", isExpanded: $showsSkills) {
                Label("Skills", systemImage: "square.stack.3d.up")
                    .badge(skillCount)
                    .tag(SidebarItem.library(.all))
                Label("Discover", systemImage: "safari")
                    .tag(SidebarItem.discover)
                CleanupSidebarRow()
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(
            min: Metrics.sidebarMinWidth,
            ideal: Metrics.sidebarIdealWidth,
            max: 300
        )
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("New", systemImage: "plus") {
                    Button("New Skill…", systemImage: "doc.badge.plus", action: newSkill)
                        .keyboardShortcut("n")
                    Button("New Group…", systemImage: "folder.badge.plus") { naming = .create }
                }
                .help("Create a skill or group")
            }
        }
        // At the foot of the sidebar, like Claude and Mail: the toolbar above
        // a narrow sidebar pushed it into the overflow menu. A safe-area bar, so
        // the list fades under it with the system's scroll edge instead of
        // showing through it.
        .safeAreaBar(edge: .bottom, spacing: 0) {
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.spacingM)
                    .padding(.vertical, Metrics.spacingS)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Open Clove settings (⌘,)")
            .padding(.horizontal, Metrics.spacingS)
            .padding(.bottom, Metrics.spacingS)
        }
        .groupNaming($naming)
    }

    /// Zero shows no badge, like the system's own sidebars.
    private var skillCount: Text? {
        model.catalog.isEmpty ? nil : Text(model.catalog.count, format: .number)
    }

    private func newSkill() {
        model.isShowingSkillBuilder = true
    }
}
