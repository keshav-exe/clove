import SwiftUI

/// What's filling this Mac, what's safe to clear, then the biggest things on
/// it. Pick a kind and the page narrows to it.
struct StoragePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let storage = model.storage
        OverviewPage {
            StorageOverview(storage: storage)

            if !storage.history.isEmpty {
                Card(title: "Recently cleared", note: "Put anything back until you empty the Trash") {
                    ForEach(storage.history) { HistoryRow(storage: storage, record: $0) }
                }
            }
            if !storage.kept.isEmpty {
                Card(title: "Always kept", note: "Never cleared or suggested") {
                    ForEach(storage.kept, id: \.self) { KeptRow(storage: storage, path: $0) }
                }
            }
        }
        .navigationTitle("Storage")
        .modifier(StorageDialogs(storage: storage))
        .task { await storage.scanIfNeeded() }
        .task { await storage.scanTempIfNeeded() }
    }
}

struct StorageOverview: View {
    let storage: StorageStore

    var body: some View {
        PageHeader(title: "Storage") {
            Button("Rescan", action: storage.rescan)
                .disabled(storage.isBusy)
                .help("Measure the disk again")
        }

        Card {
            VStack(alignment: .leading, spacing: Metrics.spacingL) {
                Headline(value: free, detail: used)
                StorageBreakdown(store: storage, pinned: storage.pinned) { kind in
                    storage.pinned = storage.pinned == kind ? nil : kind
                }
            }
            .cardRow(vertical: Metrics.spacingL)
            StorageAdviceRow(storage: storage)
        }

        if storage.pinned == nil { SafeToDeleteCard(storage: storage) }
        LargestCard(storage: storage)
    }

    private var free: String {
        storage.volume.map { "\(StorageFormat.gb($0.available)) free" } ?? "Disk not measured"
    }

    private var used: String {
        guard let volume = storage.volume else { return "Rescan to check disk space." }
        return "\(StorageFormat.gb(volume.used)) used of \(StorageFormat.capacity(volume.capacity))"
    }
}

private struct StorageAdviceRow: View {
    let storage: StorageStore

    var body: some View {
        let advice = storage.advice
        HStack(spacing: Metrics.spacingM) {
            Text(line(advice))
                .prose(13)
                .monospacedDigit()
                .foregroundStyle(Palette.inkSecondary)
            Spacer(minLength: 0)
            switch advice {
            case .busy: Loader()
            case .clean(let clean, _): Button("\(clean.verb)…") { storage.pendingClean = clean }
            case .needsAccess: Button("Open Settings…", action: StorageStore.openFullDiskAccessSettings)
            case .unmeasured, .nothing: EmptyView()
            }
        }
        .cardRow()
    }

    private func line(_ advice: StorageAdvice) -> String {
        guard !storage.isBusy, let freed = storage.freed else { return advice.text }
        let done = freed.record == nil ? "Freed \(StorageFormat.gb(freed.bytes))." : "Moved \(StorageFormat.gb(freed.bytes)) to the Trash."
        return "\(done) \(advice.text)"
    }
}

private struct LargestCard: View {
    let storage: StorageStore

    var body: some View {
        let rows = storage.largest()
        let pinned = storage.pinned
        let isRestricted = pinned.flatMap { storage.reports[$0] }?.isRestricted == true

        Card(title: pinned.map { "Largest in \($0.title)" } ?? "Largest items", note: rows.isEmpty ? nil : rows.count.formatted()) {
            if pinned != nil {
                Button("Show All") { storage.pinned = nil }
                    .buttonStyle(.link)
            }
        } content: {
            if isRestricted {
                HStack {
                    Text("Some folders couldn’t be read.").prose(13).foregroundStyle(Palette.inkSecondary)
                    Spacer()
                    Button("Open Settings…", action: StorageStore.openFullDiskAccessSettings)
                }
                .cardRow()
            } else if rows.isEmpty {
                Text(emptyLine).prose(13).foregroundStyle(Palette.inkSecondary).cardRow()
            }
            ForEach(rows) { StorageRow(storage: storage, item: $0) }
        }
    }

    private var emptyLine: String {
        if storage.phase == .scanning { return "Measuring files and folders…" }
        if !storage.hasScanned { return "Rescan to find large files and folders." }
        if storage.pinned == .system { return "System data includes macOS and space outside the scanned folders." }
        return "Nothing over 50 MB here."
    }
}

/// One big thing: what it is, where it lives, how much it takes. Hovering
/// shows its actions.
private struct StorageRow: View {
    let storage: StorageStore
    let item: StorageItem
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            Image(nsImage: item.url.hasDirectoryPath && item.url.pathExtension != "app"
                  ? NSWorkspace.shared.icon(for: .folder)
                  : NSWorkspace.shared.icon(forFile: item.url.path(percentEncoded: false)))
                .resizable()
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            RowLabel(title: item.name, detail: StorageFormat.path(item.url.deletingLastPathComponent()))
            if isHovered { actions }
            StorageDot(kind: item.kind)
            RowValue(text: StorageFormat.gb(item.bytes))
        }
        .cardRow(vertical: 8)
        .background(isHovered ? Palette.hover : .clear)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Show in Finder", systemImage: "folder") { storage.reveal(item) }
            Button("Always Keep", systemImage: "lock") { storage.keep(item) }
            if item.canMoveToTrash {
                Divider()
                Button("Move to Trash", systemImage: "trash", role: .destructive) { storage.pendingTrash = item }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.name), \(StorageFormat.gb(item.bytes)), \(item.kind.title)")
        // The hover buttons, for VoiceOver and the keyboard.
        .accessibilityAction(named: "Show in Finder") { storage.reveal(item) }
        .accessibilityAction(named: "Always Keep") { storage.keep(item) }
        .accessibilityAction(named: "Move to Trash") {
            if item.canMoveToTrash { storage.pendingTrash = item }
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            Button("Show in Finder", systemImage: "folder") { storage.reveal(item) }
                .help("Show in Finder")
            Button("Always Keep", systemImage: "lock") { storage.keep(item) }
                .help("Never clear or suggest this again")
            if item.canMoveToTrash {
                Button("Move to Trash", systemImage: "trash") { storage.pendingTrash = item }
                    .help("Move to the Trash. You can put it back")
                    .disabled(storage.isBusy)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

/// Something cleared or moved to the Trash, with the way back.
private struct HistoryRow: View {
    let storage: StorageStore
    let record: StorageStore.ClearRecord

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            RowLabel(title: record.title, detail: "\(record.moves.count == 1 ? "1 item" : "\(record.moves.count.formatted()) items") · \(record.date.formatted(.relative(presentation: .named)))")
            RowValue(text: StorageFormat.gb(record.bytes))
            Button("Put Back") { Task { await storage.putBack(record) } }
                .controlSize(.small)
                .disabled(storage.isBusy)
        }
        .cardRow()
    }
}

/// A folder the person keeps out of every clear, and the way to stop.
private struct KeptRow: View {
    let storage: StorageStore
    let path: String

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            RowLabel(title: StorageFormat.path(URL(filePath: path)))
            Button("Stop Keeping") { storage.stopKeeping(path) }
                .controlSize(.small)
        }
        .cardRow()
    }
}

/// Storage's questions before anything goes, and what to say when it can't.
private struct StorageDialogs: ViewModifier {
    let storage: StorageStore

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                storage.pendingClean.map(cleanTitle) ?? "",
                isPresented: Binding { storage.pendingClean != nil } set: { if !$0 { storage.pendingClean = nil } },
                titleVisibility: .visible,
                presenting: storage.pendingClean
            ) { clean in
                Button(clean.verb, role: .destructive) { Task { await storage.clear(clean) } }
                Button("Cancel", role: .cancel) {}
            } message: { clean in
                Text(cleanMessage(clean))
            }
            .confirmationDialog(
                storage.pendingTrash.map { "Move “\($0.name)” to the Trash?" } ?? "",
                isPresented: Binding { storage.pendingTrash != nil } set: { if !$0 { storage.pendingTrash = nil } },
                titleVisibility: .visible,
                presenting: storage.pendingTrash
            ) { item in
                Button("Move to Trash", role: .destructive) {
                    storage.moveToTrash(item)
                    storage.pendingTrash = nil
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                Text("It takes \(StorageFormat.gb(item.bytes)) at \(StorageFormat.path(item.url)). You can put it back from the Trash.")
            }
            .alert(
                "Couldn't finish",
                isPresented: Binding { storage.failure != nil } set: { if !$0 { storage.failure = nil } },
                presenting: storage.failure
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { failure in
                Text(failure)
            }
    }

    private func cleanTitle(_ clean: StorageClean) -> String {
        switch clean {
        case .caches:
            let size = StorageFormat.gb(storage.clearableBytes(for: .caches))
            return storage.trashFirst ? "Move \(size) of caches to the Trash?" : "Delete \(size) of caches?"
        case .trash:
            return "Empty the Trash?"
        }
    }

    private func cleanMessage(_ clean: StorageClean) -> String {
        switch clean {
        case .caches:
            storage.trashFirst
                ? "They go to the Trash first, so you can put them back from here until you empty it. Caches for open apps, for macOS, and folders you keep are left alone."
                : "They're deleted straight away. Apps rebuild them when they need them. Caches for open apps, for macOS, and folders you keep are left alone."
        case .trash:
            "\(StorageFormat.gb(storage.bytes(of: .trash))) will be erased for good. You can't undo this."
        }
    }
}
