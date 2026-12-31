import SwiftUI

/// Walk any folder by size. Each level is sized in parallel and kept, so
/// going back up is instant.
struct ExplorerPage: View {
    @Environment(AppModel.self) private var model
    @State private var pendingTrash: CareDiskEntry?
    /// The last folder measured, kept on screen while the next one loads.
    @State private var shown: CareDiskListing?

    var body: some View {
        let care = model.macCare
        let listing = care.listing.value ?? shown
        let folderName = care.explorerFolder.lastPathComponent == "/" || care.explorerFolder.lastPathComponent.isEmpty ? "the whole disk" : care.explorerFolder.lastPathComponent

        OverviewPage {
            PageHeader(title: "Explore Disk", summary: "Open any folder to see what's inside it, biggest first.")

            HStack(spacing: Metrics.spacingS) {
                ForEach(Array(care.explorerPath.enumerated()), id: \.offset) { index, folder in
                    if index > 0 {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.inkTertiary)
                    }
                    let name = index > 0 ? folder.lastPathComponent : folder == .homeDirectory ? "Home" : StorageFormat.path(folder)
                    if index == care.explorerPath.count - 1 {
                        Text(name).prose(13, .medium).foregroundStyle(Palette.ink)
                    } else {
                        Button(name) { care.openExplorer(folder) }.buttonStyle(.link).prose(13)
                    }
                }
                Spacer()
                Menu("Start From") {
                    Button("Home") { care.explorerRoot(.homeDirectory) }
                    Button("Applications") { care.explorerRoot(URL(filePath: "/Applications")) }
                    Button("Library") { care.explorerRoot(.homeDirectory.appending(path: "Library")) }
                    Button("Whole Disk") { care.explorerRoot(URL(filePath: "/")) }
                    let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
                    let external = volumes.filter { $0.path(percentEncoded: false).hasPrefix("/Volumes/") }
                    if !external.isEmpty {
                        Divider()
                        ForEach(external, id: \.self) { volume in
                            Button(volume.lastPathComponent) { care.explorerRoot(volume) }
                        }
                    }
                }
                .fixedSize()
                Button("Rescan", systemImage: "arrow.clockwise") { care.openExplorer(refresh: true) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            .padding(.horizontal, Metrics.spacingL)

            Card(title: listing.map { "\(StorageFormat.gb($0.total)) in \(folderName)" } ?? folderName) {
                if care.listing.isLoading { Loader() }
            } content: {
                if let listing, !listing.entries.isEmpty {
                    Treemap(items: Array(listing.entries.prefix(28)), size: { Double($0.bytes) }, name: \.name, detail: { StorageFormat.gb($0.bytes) }) { entry in
                        if entry.isFolder { care.openExplorer(entry.url) }
                    }
                    .frame(height: 260)
                    .opacity(care.listing.isLoading ? 0.5 : 1)
                    .padding(Metrics.spacingL - 1)
                    .overlay(alignment: .bottom) { Hairline() }
                    ForEach(listing.entries.prefix(200)) { entry in
                        ExplorerRow(entry: entry, share: Double(entry.bytes) / Double(max(listing.entries[0].bytes, 1))) {
                            if entry.isFolder { care.openExplorer(entry.url) }
                        } onTrash: {
                            pendingTrash = entry
                        }
                    }
                } else if care.listing.isLoading {
                    SkeletonRows(count: 8)
                } else {
                    Text("This folder is empty, or macOS won't let Clove read it.")
                        .prose(13)
                        .foregroundStyle(Palette.inkSecondary)
                        .cardRow()
                }
            }
        }
        .navigationTitle("Explore Disk")
        .macCareAlert()
        .confirmationDialog(
            pendingTrash.map { "Move “\($0.name)” to the Trash?" } ?? "",
            isPresented: Binding { pendingTrash != nil } set: { if !$0 { pendingTrash = nil } },
            titleVisibility: .visible,
            presenting: pendingTrash
        ) { entry in
            Button("Move to Trash", role: .destructive) { Task { await care.trashFromExplorer(entry) } }
            Button("Cancel", role: .cancel) {}
        } message: { entry in
            Text("It takes \(StorageFormat.gb(entry.bytes)). You can put it back from Storage › Recently cleared.")
        }
        .task {
            if case .idle = care.listing { care.openExplorer() }
        }
        .onChange(of: care.listing.value?.folder) { _, _ in
            if let value = care.listing.value { shown = value }
        }
    }
}

private struct ExplorerRow: View {
    let entry: CareDiskEntry
    /// Of the biggest thing beside it, 0...1.
    let share: Double
    let onOpen: () -> Void
    let onTrash: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path(percentEncoded: false)))
                .resizable()
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            RowLabel(title: entry.name)
            if isHovered {
                HStack(spacing: 2) {
                    Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
                    Button("Move to Trash", systemImage: "trash", action: onTrash)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            }
            Capsule()
                .fill(Palette.track)
                .overlay(alignment: .leading) {
                    Capsule().fill(Palette.inkSecondary).frame(width: max(2, 72 * share))
                }
                .frame(width: 72, height: 4)
                .accessibilityHidden(true)
            RowValue(text: StorageFormat.gb(entry.bytes))
            Chevron().opacity(entry.isFolder ? 1 : 0)
        }
        .cardRow(vertical: 6)
        .background(isHovered ? Palette.hover : .clear)
        .contentShape(.rect)
        .onTapGesture(perform: onOpen)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
            Divider()
            Button("Move to Trash", systemImage: "trash", role: .destructive, action: onTrash)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(entry.name), \(StorageFormat.gb(entry.bytes))")
        .accessibilityAction(named: "Open", onOpen)
        .accessibilityAction(named: "Move to Trash", onTrash)
    }
}
