import SwiftUI

/// Everything worth clearing on this Mac, one row per section, ticked where
/// it's safe. Open a section to choose inside it. It all goes to the Trash.
struct CleanPage: View {
    @Environment(AppModel.self) private var model
    @State private var isConfirming = false

    var body: some View {
        let care = model.macCare

        OverviewPage {
            PageHeader(title: "Clean", info: "What's safe to clear is ticked for you. Everything goes to the Trash first.") {
                Button("Look Again") { care.scanClean() }
                    .disabled(care.cleanState == .scanning || care.isCleaning)
            }
            CleanOverview(care: care) { isConfirming = true }
        }
        .navigationTitle("Clean")
        .macCareAlert()
        .confirmationDialog("Move \(StorageFormat.gb(care.selectedCleanBytes)) to the Trash?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { Task { await care.clean() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Caches come back as apps need them. Project folders need an install or build before they run. You can put anything back from Storage › Recently cleared until you empty the Trash.")
        }
        .onAppear { care.scanCleanIfNeeded() }
    }
}

private struct CleanOverview: View {
    let care: MacCareStore
    let clean: () -> Void

    var body: some View {
        let total = care.cleanItems.reduce(Int64(0)) { $0 + $1.bytes }
        let sections = CareCleanSection.allCases
            .map { CleanGroup(section: $0, rows: care.cleanFindings(in: $0)) }
            .filter { !$0.rows.isEmpty }
            .sorted { $0.bytes > $1.bytes }

        Card {
            HStack(spacing: Metrics.spacingL) {
                if care.cleanState == .done {
                    Headline(value: "\(StorageFormat.gb(care.selectedCleanBytes)) selected", detail: "of \(StorageFormat.gb(total)) found")
                    if care.isCleaning { Loader() }
                    Button("Clean…", action: clean)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(care.selectedCleanBytes == 0 || care.isCleaning)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Headline(value: "\(StorageFormat.gb(total)) found", detail: "Looking through your Mac…")
                    Loader()
                }
            }
            .cardRow(vertical: Metrics.spacingL)
            if let last = care.lastCleaned {
                Text(summary(last)).prose(13).foregroundStyle(Palette.inkSecondary).cardRow()
            }
        }

        if !sections.isEmpty {
            Card(title: "Found") {
                ForEach(sections) { CleanSectionRows(care: care, group: $0) }
            }
        } else if care.cleanState == .done {
            Card {
                HStack(spacing: Metrics.spacingM) {
                    RowSymbol("checkmark.circle")
                    RowLabel(title: "Nothing worth clearing")
                }
                .cardRow()
            }
        }
    }

    private func summary(_ last: (bytes: Int64, items: Int, failures: Int)) -> String {
        let stayed = last.failures > 0 ? " \(last.failures) \(last.failures == 1 ? "was" : "were") in use and stayed." : ""
        return "Cleared \(StorageFormat.gb(last.bytes)) from \(last.items) item\(last.items == 1 ? "" : "s").\(stayed)"
    }
}

private struct CleanGroup: Identifiable {
    let section: CareCleanSection
    let rows: [CareCleanFinding]
    var bytes: Int64 { rows.reduce(0) { $0 + $1.bytes } }
    var id: CareCleanSection { section }
}

private struct CleanSectionRows: View {
    @Bindable var care: MacCareStore
    let group: CleanGroup
    @State private var isExpanded = false

    var body: some View {
        let available = group.rows.filter { $0.inUseBy == nil }

        HStack(spacing: Metrics.spacingM) {
            // Mixed when only part of the section is ticked.
            Group {
                if available.isEmpty {
                    Toggle(group.section.title, isOn: .constant(false)).disabled(true)
                } else {
                    Toggle(group.section.title, sources: available.map { $care.isTicked($0.id) }, isOn: \.self)
                }
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            RowSymbol(group.section.symbol)
            RowLabel(title: group.section.title)
            RowValue(text: StorageFormat.gb(group.bytes))
            Chevron(isOpen: isExpanded)
        }
        .cardRow()
        .contentShape(.rect)
        .help(group.section.what)
        .onTapGesture { isExpanded.toggle() }
        .accessibilityAction(named: isExpanded ? "Collapse" : "Expand") { isExpanded.toggle() }

        if isExpanded {
            ForEach(group.rows) { CleanRow(row: $0, isOn: $care.isTicked($0.id)) }
        }
    }
}

private extension Bindable<MacCareStore> {
    @MainActor
    func isTicked(_ id: CareCleanFinding.ID) -> Binding<Bool> {
        let care = wrappedValue
        return Binding { care.cleanSelection.contains(id) } set: { on in
            if on { care.cleanSelection.insert(id) } else { care.cleanSelection.remove(id) }
        }
    }
}

private struct CleanRow: View {
    let row: CareCleanFinding
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: Metrics.spacingM) {
            Toggle(row.title, isOn: $isOn)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(row.inUseBy != nil)
            RowLabel(title: row.title, detail: place)
            if let badge { Badge(text: badge) }
            RowValue(text: StorageFormat.gb(row.bytes))
                // Under the section's size, clear of its chevron.
                .padding(.trailing, 12 + Metrics.spacingM)
        }
        .padding(.leading, Metrics.spacingXL)
        .cardRow(vertical: 8)
        .contentShape(.rect)
        .onTapGesture { if row.inUseBy == nil { isOn.toggle() } }
        .contextMenu {
            Button("Show in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting(row.finding.targets.prefix(20).map(\.url))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isOn ? "Selected" : "Not selected")
    }

    private var badge: String? {
        if let app = row.inUseBy { return "Quit \(app) first" }
        if row.isRecent { return "Built this week" }
        return row.finding.spot.safety == .checkFirst ? "Check first" : nil
    }

    private var place: String {
        if row.section == .projects { return row.finding.spot.what }
        let targets = row.finding.targets
        guard let first = targets.first else { return "" }
        if targets.count == 1 { return StorageFormat.path(first.url) }
        return "\(targets.count) items in \(StorageFormat.path(first.root))\(Set(targets.map(\.root)).count > 1 ? " and more" : "")"
    }
}

extension View {
    /// The Mac care pages' shared "couldn't finish" alert.
    func macCareAlert() -> some View {
        modifier(MacCareAlert())
    }
}

private struct MacCareAlert: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let care = model.macCare
        content.alert(
            "Couldn't finish",
            isPresented: Binding { care.failure != nil } set: { if !$0 { care.failure = nil } },
            presenting: care.failure
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            Text(failure)
        }
    }
}
