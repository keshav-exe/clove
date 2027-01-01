import SwiftUI

/// One shortcut that puts windows side by side.
struct WindowsSettingsPane: View {
    @Environment(AppModel.self) private var model
    @State private var isAllowed = AccessibilityAccess.isGranted

    var body: some View {
        @Bindable var settings = model.settings
        let chord = settings.snapHotKey
        let held = chord.map { Array($0.modifiers.symbols).map(String.init) } ?? []

        SettingsPage {
            Section {
                SnapPreview()
                if !isAllowed {
                    SettingsRow(title: "Let Clove move windows", hint: "Turn on Clove under Accessibility, then come back here", symbol: "hand.raised.fill", tint: Palette.Vivid.yellow) {
                        Button("Allow…") {
                            AccessibilityAccess.requestPrompt()
                            AccessibilityAccess.openSettings()
                        }
                        .controlSize(.small)
                    }
                }
                SettingsRow(title: "Snap a window beside this one", hint: "From any app. Delete clears it", symbol: "rectangle.split.2x1.fill", tint: Palette.Vivid.blue) {
                    KeyRecorderView(chord: $settings.snapHotKey)
                        .fixedSize()
                }
                if chord != nil, !settings.snapHotKeyIsRegistered {
                    SettingsRow(title: "Another app is using that shortcut", hint: "Pick a different one", symbol: "exclamationmark.triangle.fill", tint: Palette.Vivid.yellow) { EmptyView() }
                }
            } header: {
                SettingsHeader(title: "Snap", info: "Tap the shortcut and the next window slides into the space that's left. Your window keeps the keyboard. Tap again for the window after that.")
            }

            if let chord {
                Section {
                    row("Next window", "forward.end", [chord.keyName])
                    row("Any window", "macwindow.on.rectangle", ["↑", "↓"])
                    row("Other side", "arrow.left.arrow.right", ["←", "→"])
                    row("Put windows back", "arrow.uturn.backward", ["Z"])
                    row("Cancel", "xmark", ["esc"])
                } header: {
                    SettingsHeader(title: "Keep Holding \(held.joined()) to Choose", info: "Let go and the window drops into place. With three or more windows out, the last choice arranges them all.")
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isAllowed = AccessibilityAccess.isGranted
        }
    }

    private func row(_ action: String, _ symbol: String, _ keys: [String]) -> some View {
        LabeledContent {
            KeyCaps(keys: keys)
        } label: {
            SettingsLabel(title: action, symbol: symbol, tint: Color(white: 0.45))
        }
    }
}
