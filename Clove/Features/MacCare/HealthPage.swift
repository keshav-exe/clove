import SwiftUI

/// How the Mac is doing: a score, what's pulling it down, and its live
/// charts. Samples every two seconds, only while the page is open.
struct HealthPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let care = model.macCare
        OverviewPage {
            HealthOverview(history: care.healthHistory) { model.show(.running) }
        }
        .navigationTitle("Health")
        .whileWindowVisible { await care.watchHealth() }
    }
}

struct HealthOverview: View {
    let history: [CareHealthSnapshot]
    let openActivity: () -> Void

    var body: some View {
        let snapshot = history.last
        PageHeader(title: "Health", summary: summary(snapshot?.hardware))

        if let snapshot {
            let score = CareHealthScore.calculate(snapshot)
            Card {
                HStack(spacing: Metrics.spacingL) {
                    ScoreRing(score: score.score)
                    RowLabel(title: score.label, detail: score.issues.isEmpty ? "Nothing needs attention." : score.issues.formatted(.list(type: .and)), wraps: true)
                    Button("See What's Busy", action: openActivity)
                }
                .cardRow(vertical: Metrics.spacingL)
            }
            SystemCharts(history: history)
            StatStrip(stats: stats(snapshot))
        } else {
            Card {
                LoadingState(title: "Taking a first reading…").frame(height: 220)
            }
        }
    }

    private func summary(_ hardware: CareHealthSnapshot.Hardware?) -> String {
        guard let hardware, !hardware.chip.isEmpty else { return "Processor, memory, disk, network and battery, live." }
        return "\(hardware.chip) · \(StorageFormat.capacity(hardware.memory)) memory · \(hardware.os)"
    }

    private func stats(_ s: CareHealthSnapshot) -> [Stat] {
        [
            Stat(label: "Disk", value: "\(Int(s.diskPercent.rounded()))%",
                 note: "\(StorageFormat.gb(s.diskFree)) free", level: s.diskPercent / 100, warns: s.isDiskAlmostFull),
            power(s),
            Stat(label: "Uptime", value: uptime(s.uptime), note: s.battery == nil ? "since the last restart" : "Running \(s.thermal.word.lowercased())"),
        ]
    }

    /// A Mac without a battery shows its temperature there instead.
    private func power(_ s: CareHealthSnapshot) -> Stat {
        guard let battery = s.battery else { return Stat(label: "Temperature", value: s.thermal.word, note: s.thermal.advice) }
        let capacity = battery.health > 0 ? "\(battery.health)% capacity, " : ""
        return Stat(label: battery.isCharging ? "Battery, charging" : "Battery", value: "\(battery.percent)%", note: "\(capacity)\(battery.cycles) cycles")
    }

    private func uptime(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .narrow, maximumUnitCount: 2))
    }
}
