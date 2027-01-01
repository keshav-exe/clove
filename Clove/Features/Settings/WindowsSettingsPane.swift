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
                    SettingsRow(title: "Let Clove move windows", symbol: "hand.raised.fill", tint: Palette.Vivid.yellow) {
                        Button("Allow…") {
                            PermissionGuide.shared.show(.accessibility)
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
                ShortcutClash(chords: chord.map(SystemShortcuts.snapping) ?? [])
                SettingsToggle(
                    title: "Resize snapped windows together",
                    hint: "Drag an edge and the windows beside it make room",
                    symbol: "arrow.left.and.right.square.fill", tint: Palette.Vivid.green,
                    isOn: $settings.snapLinksWindows
                )
            } header: {
                SettingsHeader(title: "Snap", info: "Tap the shortcut and the next window slides into the space that's left. Your window keeps the keyboard. Tap again for the window after that.")
            }

            Section {
                ForEach($settings.windowArrangements) { $arrangement in
                    ArrangementRow(arrangement: $arrangement) {
                        settings.windowArrangements.removeAll { $0.id == arrangement.id }
                    }
                }
                Button("Save What's on Screen", systemImage: "plus") { WindowBridge.shared.saveArrangement() }
                    .buttonStyle(.borderless)
            } header: {
                SettingsHeader(title: "Saved Arrangements", info: "Brings back windows where you had them, and opens the apps that aren't running. Find them by name in Clove's search too.")
            }

            if let chord {
                Section {
                    row("Next window", "forward.end", [chord.keyName])
                    row("Any window", "macwindow.on.rectangle", ["↑", "↓"])
                    row("Layout", "rectangle.3.group", ["[", "]"])
                    row("Smaller or bigger", "arrow.up.left.and.arrow.down.right", ["−", "+"])
                    row("Other side", "arrow.left.arrow.right", ["←", "→"])
                    row("Next display", "display.2", ["D"])
                    row("Put windows back", "arrow.uturn.backward", ["Z"])
                    row("Cancel", "xmark", ["esc"])
                } header: {
                    SettingsHeader(title: "Keep Holding \(held.joined()) to Choose", info: "Let go and everything drops into place. Layouts show up as you have the windows for them. With just one window, the arrows move it to an edge or a corner.")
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

/// A saved arrangement: what it looks like, its name, and a way back to it.
private struct ArrangementRow: View {
    @Binding var arrangement: SavedArrangement
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            LayoutGlyph(frames: arrangement.windows.map(\.frame), marked: nil)
                .frame(width: 42, height: 27)
                .padding(3)
                .background(.primary.opacity(0.06), in: .rect(cornerRadius: 6, style: .continuous))
            TextField("Name", text: $arrangement.name)
                .labelsHidden()
                .textFieldStyle(.plain)
                .hint(arrangement.apps.formatted())
            Button("Open") { WindowBridge.shared.restoreArrangement(arrangement) }
                .controlSize(.small)
            Button("Delete", systemImage: "trash", action: delete)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
    }
}
