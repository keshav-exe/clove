import AppKit
import SwiftUI

struct PrivacySettingsPane: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingReset = false
    @State private var accessibility = AccessibilityAccess.isGranted

    var body: some View {
        SettingsPage {
            Section {
                SettingsRow(title: "Accessibility", note: "Pastes skills, snaps windows, tucks icons", symbol: "accessibility", tint: Palette.Vivid.blue) {
                    if accessibility {
                        StatusBadge(text: "Allowed")
                    } else {
                        Button("Allow…") { PermissionGuide.shared.show(.accessibility) }
                    }
                }
            } header: {
                SettingsHeader(title: "Permissions", info: "Without it, Clove copies a skill and you paste it yourself, and it can't move windows or menu bar icons.")
            }

            Section {
                ForEach(PrivacyPromise.all) { promise in
                    SettingsLabel(title: promise.title, hint: promise.detail, symbol: promise.symbolName, tint: Palette.Vivid.green)
                }
            } header: {
                SettingsHeader(title: "Clove's Promise", info: PrivacyPromise.connections)
            }

            Section {
                SettingsRow(title: "Your groups", hint: "Saved in one file on this Mac", symbol: "doc.fill", tint: Color(white: 0.45)) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.tagsFileURL]) }
                }
                SettingsRow(title: "Delete all groups", hint: "Your SKILL.md files stay as they are", symbol: "trash.fill", tint: Palette.Vivid.red) {
                    Button("Delete…", role: .destructive) { isConfirmingReset = true }
                }
            } header: {
                Text("Your Data")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            accessibility = AccessibilityAccess.isGranted
        }
        .confirmationDialog("Delete all local groups?", isPresented: $isConfirmingReset, titleVisibility: .visible) {
            Button("Delete Groups", role: .destructive, action: model.resetLocalTags)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your SKILL.md files are not changed. Only groups you created in Clove are removed.")
        }
    }
}
