import SwiftUI

/// Maintenance tasks, ticked, run in one go. Tasks that need root share one
/// macOS password prompt.
struct OptimizePage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let care = model.macCare
        let selected = CareOptimizeTask.allCases.filter { care.optimizeSelection.contains($0) }

        OverviewPage {
            PageHeader(title: "Optimize", summary: "Refresh caches and services, compact databases, and repair small things that slow a Mac down. Nothing here deletes your files.")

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
        return selected.contains(where: \.needsAdmin) ? "macOS asks for your password once, for all of them." : "None of these need your password."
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

        HStack(alignment: .top, spacing: Metrics.spacingM) {
            Toggle(task.title, isOn: isOn)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(care.isOptimizing)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Metrics.spacingS) {
                    Text(task.title).prose(13, .medium).foregroundStyle(Palette.ink)
                    if task.needsAdmin { Badge(text: "Password") }
                    if task.needsFullDiskAccess { Badge(text: "Full Disk Access") }
                }
                Text(task.detail)
                    .prose(12)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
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
        }
        .cardRow()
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
                RowLabel(
                    title: "Touch ID for sudo",
                    detail: CareTouchID.isAvailable
                        ? "Approve sudo with your fingerprint. Clove writes /etc/pam.d/sudo_local, which macOS keeps across updates, and asks for your password once."
                        : "This Mac doesn't have Touch ID's sudo module.",
                    wraps: true
                )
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
