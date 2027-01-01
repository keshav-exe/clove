import SwiftUI

/// Maintenance tasks, ticked, run in one go. Tasks that need root share one
/// macOS password prompt.
struct OptimizePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let care = model.macCare
        let selected = CareOptimizeTask.allCases.filter { care.optimizeSelection.contains($0) }

        OverviewPage {
            PageHeader(title: "Optimize", info: "Point at a task to see exactly what it does. Nothing here deletes your files.")

            Card {
                HStack(spacing: Metrics.spacingL) {
                    Headline(value: headline(selected), detail: detail(selected))
                    if care.isOptimizing { Loader() }
                    Button("Run") { Task { await care.optimize() } }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(selected.isEmpty || care.isOptimizing)
                        .keyboardShortcut(.defaultAction)
                }
                .cardRow(vertical: Metrics.spacingL)
            }

            Card(title: "Maintenance") {
                ForEach(CareOptimizeTask.allCases) { OptimizeRow(task: $0) }
            }

            TouchIDCard()
        }
        .navigationTitle("Optimize")
        .macCareAlert()
    }

    private var finished: [CareOptimizeTask] {
        model.macCare.optimizeQueue.filter { model.macCare.optimizeResults[$0] != nil }
    }

    private func headline(_ selected: [CareOptimizeTask]) -> String {
        let care = model.macCare
        if care.isOptimizing { return "\(finished.count) of \(care.optimizeQueue.count) done" }
        return "\(selected.count) task\(selected.count == 1 ? "" : "s") selected"
    }

    private func detail(_ selected: [CareOptimizeTask]) -> String {
        let care = model.macCare
        if let task = care.optimizing { return "\(task.title)…" }
        if !finished.isEmpty { return "Last run: \(runSummary(finished))." }
        return selected.contains(where: \.needsAdmin) ? "Asks for your password once" : "No password needed"
    }

    private func runSummary(_ finished: [CareOptimizeTask]) -> String {
        let results = finished.compactMap { model.macCare.optimizeResults[$0] }
        let done = results.filter { $0.status == .done }.count
        let failed = results.filter { $0.status == .failed }.count
        return "\(done) done" + (failed > 0 ? ", \(failed) need a look" : "") + (results.count - done - failed > 0 ? ", \(results.count - done - failed) skipped" : "")
    }
}

private struct OptimizeRow: View {
    @Environment(AppModel.self) private var model
    let task: CareOptimizeTask

    var body: some View {
        let care = model.macCare
        let isOn = Binding {
            care.optimizeSelection.contains(task)
        } set: { on in
            if on { care.optimizeSelection.insert(task) } else { care.optimizeSelection.remove(task) }
        }
        let result = care.optimizeResults[task]

        HStack(spacing: Metrics.spacingM) {
            Toggle(task.title, isOn: isOn)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(care.isOptimizing)
                .accessibilityHint(task.detail)
            RowSymbol(task.symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.title).prose(13, .medium).foregroundStyle(Palette.ink)
                if let result {
                    HStack(spacing: 4) {
                        Image(systemName: symbol(result.status))
                            .foregroundStyle(tint(result.status))
                        Text(result.message)
                            .foregroundStyle(Palette.ink)
                        if !result.paths.isEmpty {
                            Button("Show") { NSWorkspace.shared.activateFileViewerSelecting(result.paths) }
                                .buttonStyle(.link)
                        }
                    }
                    .prose(12)
                }
            }
            Spacer(minLength: 0)
            if care.optimizing == task { Loader() }
            if task.needsAdmin { need("lock", "Needs your password") }
            if task.needsFullDiskAccess { need("hand.raised", "Needs Full Disk Access") }
        }
        .cardRow()
        .contentShape(.rect)
        .help(task.detail)
    }

    private func need(_ symbol: String, _ label: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 12))
            .foregroundStyle(Palette.inkTertiary)
            .frame(width: 16, height: 24)
            .contentShape(.rect)
            .help(label)
            .accessibilityLabel(label)
    }

    private func symbol(_ status: CareOptimizeResult.Status) -> String {
        switch status {
        case .done: "checkmark.circle.fill"
        case .skipped: "minus.circle"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private func tint(_ status: CareOptimizeResult.Status) -> Color {
        switch status {
        case .done: Palette.mint
        case .skipped: Palette.inkTertiary
        case .failed: Palette.Vivid.orange
        }
    }
}

private struct TouchIDCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let care = model.macCare
        Card(title: "Terminal") {
            HStack(spacing: Metrics.spacingL) {
                RowSymbol("touchid")
                RowLabel(
                    title: "Touch ID for sudo",
                    detail: CareTouchID.isAvailable ? "Writes /etc/pam.d/sudo_local" : "Not available on this Mac"
                )
                .help("Approve sudo with your fingerprint. macOS keeps this across updates and asks for your password once.")
                if care.isChangingTouchID { Loader() }
                Toggle("Touch ID for sudo", isOn: Binding {
                    care.touchIDEnabled
                } set: { on in
                    Task { await care.setTouchID(on) }
                })
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(!CareTouchID.isAvailable || care.isChangingTouchID)
            }
            .cardRow()
        }
    }
}
