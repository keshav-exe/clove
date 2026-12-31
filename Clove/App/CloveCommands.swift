import SwiftUI

struct CloveCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // From here, not the window: Clove can start without one, and still
        // has to be able to open it.
        let _ = LibraryWindowTracker.shared.registerOpenWindow { openWindow(id: CloveWindowID.library) }

        CommandGroup(replacing: .newItem) {
            Button("New Skill…", systemImage: "doc.badge.plus") {
                WindowBridge.shared.showLibraryWindow()
                model.isShowingSkillBuilder = true
            }
            .keyboardShortcut("n")
        }

        CommandGroup(after: .newItem) {
            Button("Refresh Skills", systemImage: "arrow.clockwise") {
                Task { await model.refresh() }
            }
            .keyboardShortcut("r")
        }

        CommandGroup(after: .sidebar) {
            Divider()

            Button("Quick Access Panel", systemImage: "command") {
                WindowBridge.shared.toggleQuickPanel()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])

            Toggle("Keep Panel on Top", isOn: keepOnTop)
        }
    }

    private var keepOnTop: Binding<Bool> {
        Binding {
            model.settings.keepPanelOnTop
        } set: { newValue in
            model.settings.keepPanelOnTop = newValue
        }
    }
}
