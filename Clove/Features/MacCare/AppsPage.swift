import SwiftUI

/// Every app you installed, biggest or least used first. Pick one to see
/// what it leaves behind and remove it whole, or slim it to one architecture.
struct AppsPage: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var order: Order = .size

    enum Order: String, CaseIterable, Identifiable {
        case size = "Largest"
        case lastUsed = "Least used"
        case name = "Name"
        var id: Self { self }
    }

    var body: some View {
        @Bindable var care = model.macCare
        let all = care.apps.value ?? []
        let apps = sorted(filtered(all))

        ListPage(selection: $care.appSelection, order: apps.map(\.id)) {
            PageHeader(title: "Apps", summary: "Pick an app to see what it leaves behind, or to remove it with everything it made.")
            if !all.isEmpty {
                StatStrip(stats: stats(all))
                Card(title: query.isEmpty ? "All apps" : "Results", note: apps.count.formatted()) {
                    Picker("Sort by", selection: $order) {
                        ForEach(Order.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                } content: {
                    if apps.isEmpty {
                        Text("No apps match “\(query)”.").prose(13).foregroundStyle(Palette.inkSecondary).cardRow()
                    }
                    ForEach(apps) { app in
                        SelectableRow(id: app.id, selection: $care.appSelection) { AppRow(app: app) }
                    }
                }
            }
        }
        .overlay {
            if care.apps.isLoading, all.isEmpty { LoadingState(title: "Finding your apps…") }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search apps")
        .navigationTitle("Apps")
        .toolbar {
            Button("Reload", systemImage: "arrow.clockwise") { Task { await care.loadApps() } }
        }
        .macCareAlert()
        .task { await care.loadAppsIfNeeded() }
    }

    private func stats(_ all: [CareApp]) -> [Stat] {
        let cutoff = Date.now.addingTimeInterval(-90 * 86_400)
        let unused = all.filter { ($0.lastUsed ?? .distantPast) < cutoff }
        let size = { (apps: [CareApp]) in StorageFormat.gb(apps.reduce(0) { $0 + $1.bytes }) }
        return [
            Stat(label: "Installed", value: all.count.formatted(), note: "apps"),
            Stat(label: "Space used", value: size(all), note: "by the apps themselves"),
            Stat(label: "Not opened in 3 months", value: size(unused), note: unused.count == 1 ? "in 1 app" : "in \(unused.count) apps") { order = .lastUsed },
        ]
    }

    private func filtered(_ apps: [CareApp]) -> [CareApp] {
        guard !query.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query) }
    }

    private func sorted(_ apps: [CareApp]) -> [CareApp] {
        switch order {
        case .size: apps.sorted { $0.bytes > $1.bytes }
        case .lastUsed: apps.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        case .name: apps
        }
    }
}

private struct AppRow: View {
    let app: CareApp

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path(percentEncoded: false)))
                .resizable()
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            RowLabel(title: app.name, detail: LastUsed.text(app.lastUsed))
            RowValue(text: app.bytes > 0 ? StorageFormat.gb(app.bytes) : "…")
        }
    }
}

enum LastUsed {
    static func text(_ date: Date?) -> String {
        guard let date else { return "Never opened" }
        return "Opened " + date.formatted(.relative(presentation: .named))
    }
}

/// The inspector: what the app takes, what it leaves, and the two actions.
struct AppDetail: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirmingUninstall = false
    @State private var isConfirmingSlim = false

    var body: some View {
        let care = model.macCare
        if let app = care.selectedApp {
            let files = care.leftovers[app.id]
            let leftoverBytes = (files ?? []).reduce(Int64(0)) { $0 + $1.bytes }
            let system = (files ?? []).filter(\.needsAdmin)

            ScrollView {
                VStack(alignment: .leading, spacing: Metrics.spacingXL) {
                    HStack(spacing: Metrics.spacingM) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path(percentEncoded: false)))
                            .resizable()
                            .frame(width: 48, height: 48)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).display(20).foregroundStyle(Palette.ink)
                            Text(app.bundleID).codeLabel(11).foregroundStyle(Palette.inkSecondary).textSelection(.enabled)
                        }
                    }

                    Card {
                        DetailLine(label: "App", value: StorageFormat.gb(app.bytes))
                        DetailLine(label: "Leftovers", value: files == nil ? "Looking…" : StorageFormat.gb(leftoverBytes))
                        DetailLine(label: "Last used", value: app.lastUsed?.formatted(date: .abbreviated, time: .omitted) ?? "Never")
                        DetailLine(label: "From", value: app.isAppStore ? "App Store" : "Downloaded")
                    }

                    HStack {
                        Button("Uninstall…", role: .destructive) { isConfirmingUninstall = true }
                            .buttonStyle(.borderedProminent)
                            .tint(Palette.destructive)
                            .disabled(care.isUninstalling || files == nil)
                        if care.isUninstalling { Loader() }
                        Spacer()
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
                    }

                    if let slim = care.slimCandidates[app.id], slim.intelBytes > 0 || slim.skipReason == "Already slim" {
                        SlimCard(candidate: slim, isConfirming: $isConfirmingSlim)
                    }

                    if let files, !files.isEmpty {
                        Card(title: "What it leaves behind", note: files.count.formatted()) {
                            ForEach(files) { file in
                                HStack(spacing: Metrics.spacingS) {
                                    RowLabel(title: file.url.lastPathComponent, detail: StorageFormat.path(file.url.deletingLastPathComponent()))
                                    if file.needsAdmin { Badge(text: "System") }
                                    RowValue(text: StorageFormat.gb(file.bytes))
                                }
                                .cardRow(vertical: 8)
                                .contextMenu {
                                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Palette.background)
            .task(id: app.id) { await care.inspect(app) }
            .confirmationDialog("Uninstall \(app.name)?", isPresented: $isConfirmingUninstall, titleVisibility: .visible) {
                Button("Move to Trash", role: .destructive) { Task { await care.uninstall(app) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The app and \((files ?? []).count - system.count) leftover file\((files ?? []).count - system.count == 1 ? "" : "s") go to the Trash, \(StorageFormat.gb(app.bytes + leftoverBytes)) in all. You can put them back from Storage › Recently cleared." + (system.isEmpty ? "" : " \(system.count) system file\(system.count == 1 ? "" : "s") in /Library need your password and are deleted for good."))
            }
            .confirmationDialog("Remove Intel code from \(app.name)?", isPresented: $isConfirmingSlim, titleVisibility: .visible) {
                Button("Remove Intel Code") { Task { await care.slim(app) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clove slims a copy, checks its signature with macOS, and only then swaps it in. The original goes to the Trash. The app won't run on Intel Macs or under Rosetta afterwards; its next update brings the Intel code back.")
            }
        } else {
            ContentUnavailableView("No App Selected", systemImage: "app.dashed")
        }
    }
}

private struct SlimCard: View {
    @Environment(AppModel.self) private var model
    let candidate: CareSlimCandidate
    @Binding var isConfirming: Bool

    var body: some View {
        let care = model.macCare
        Card {
            HStack(spacing: Metrics.spacingM) {
                RowLabel(
                    title: candidate.intelBytes > 0 ? "Intel code, \(StorageFormat.gb(candidate.intelBytes))" : "Intel code",
                    detail: candidate.skipReason.map { "Can't slim: \($0.lowercased())." } ?? "Code for Intel Macs that this Mac never runs.",
                    wraps: true
                )
                if care.slimming == candidate.id {
                    Loader()
                } else if candidate.skipReason == nil {
                    Button("Slim…") { isConfirming = true }
                        .disabled(care.slimming != nil)
                }
            }
            .cardRow()
        }
    }
}

private struct DetailLine: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).foregroundStyle(Palette.inkSecondary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(Palette.ink)
        }
        .prose(13)
        .padding(.horizontal, Metrics.spacingL)
        .frame(height: 36)
        .overlay(alignment: .bottom) { Hairline() }
    }
}
