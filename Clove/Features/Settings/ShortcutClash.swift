import SwiftUI

/// Speaks up when macOS answers to the same keys. Nothing to see otherwise.
struct ShortcutClash: View {
    let chords: [KeyChord]
    @State private var taken: Set<KeyChord> = []

    var body: some View {
        Group {
            if let clash = SystemShortcuts.clash(with: chords, in: taken) {
                SettingsRow(
                    title: "macOS also uses \(clash.displayString)", hint: "Pick different keys here, or turn that one off in System Settings › Keyboard › Keyboard Shortcuts",
                    symbol: "exclamationmark.triangle.fill", tint: Palette.Vivid.yellow
                ) { EmptyView() }
            }
        }
        .onChange(of: chords, initial: true) { taken = SystemShortcuts.current() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            taken = SystemShortcuts.current()
        }
    }
}
