import SwiftUI

/// Page shortcuts open Clove. Maintenance tasks report their result in place.
struct ShortcutStrip: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    let shortcuts: [CareShortcut]
    /// The chip waiting for its second tap.
    @State private var armed: CareShortcut?
    /// A line to show on a chip for a moment after it ran.
    @State private var said: [CareShortcut: String] = [:]
    @State private var busy: CareShortcut?

    var body: some View {
        let limit = CareShortcut.suggestedLimit
        let rows = (shortcuts.count + limit - 1) / limit
        let columns = (shortcuts.count + rows - 1) / max(1, rows)
        VStack(spacing: Metrics.islandGap) {
            ForEach(0..<rows, id: \.self) { row in
                let items = shortcuts.dropFirst(row * columns).prefix(columns)
                HStack(spacing: Metrics.spacingL) {
                    ForEach(items) { chip($0) }
                    // A short last row keeps the columns above it.
                    ForEach(items.count..<columns, id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
                    }
                }
            }
        }
    }

    private func chip(_ shortcut: CareShortcut) -> some View {
        let isArmed = armed == shortcut
        let isBusy = busy == shortcut || (shortcut.task != nil && model.macCare.quickTask == shortcut.task)
        return Button {
            tap(shortcut)
        } label: {
            HStack(spacing: 5) {
                if isBusy {
                    Loader(size: 12)
                } else if !isArmed {
                    Image(systemName: said[shortcut] == nil ? shortcut.symbol : "checkmark")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(shortcut == .refreshThumbnails && said[shortcut] == nil ? "Thumbnails" : label(shortcut, armed: isArmed))
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            .foregroundStyle(isArmed ? Palette.Vivid.red : (said[shortcut] == nil ? Color.primary.opacity(0.85) : Palette.mint))
            .monospacedDigit()
            .minimumScaleFactor(0.82)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 18)
        }
        .buttonStyle(NowButtonStyle())
        .disabled(isBusy)
        .help(said[shortcut] ?? shortcut.detail)
        .accessibilityLabel(label(shortcut, armed: isArmed))
    }

    private func label(_ shortcut: CareShortcut, armed: Bool) -> String {
        guard armed else { return said[shortcut] ?? shortcut.title }
        let bytes = model.storage.clearableBytes(for: shortcut == .emptyTrash ? .trash : .caches)
        return shortcut == .emptyTrash ? "Empty \(StorageFormat.gb(bytes))?" : "Clear \(StorageFormat.gb(bytes))?"
    }

    private func tap(_ shortcut: CareShortcut) {
        if let destination = shortcut.destination {
            openInClove(model, destination, closePanel: closePanel) {
                if shortcut == .clean { model.macCare.scanCleanIfNeeded() }
            }
            return
        }
        if shortcut.needsConfirm {
            let clean: StorageClean = shortcut == .emptyTrash ? .trash : .caches
            guard armed == shortcut else {
                guard model.storage.clearableBytes(for: clean) > 0 else {
                    say(shortcut, clean == .trash ? "Trash is empty" : "Nothing to clear")
                    return
                }
                armed = shortcut
                // Disarms itself if the second tap doesn't come.
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    if armed == shortcut { armed = nil }
                }
                return
            }
            armed = nil
            let before = model.storage.clearableBytes(for: clean)
            busy = shortcut
            Task {
                await model.storage.clear(clean)
                busy = nil
                say(shortcut, clean == .trash ? "Freed \(StorageFormat.gb(before))" : "Moved \(StorageFormat.gb(before))")
            }
            return
        }
        if let task = shortcut.task {
            Task {
                await model.macCare.runQuick(task)
                let result = model.macCare.quickResults[task]
                say(shortcut, result?.status == .done ? "Done" : (result?.message ?? "Didn't run"))
            }
        }
    }

    private func say(_ shortcut: CareShortcut, _ line: String) {
        said[shortcut] = line
        Task {
            try? await Task.sleep(for: .seconds(3))
            if said[shortcut] == line { said[shortcut] = nil }
        }
    }
}
