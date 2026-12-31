import Foundation
import Testing
@testable import Clove

@MainActor
struct NowLayoutTests {
    @Test func sectionsMoveHideAndComeBackInPlace() {
        let name = "clove.now-layout.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = SettingsStore(defaults: defaults)
        #expect(settings.nowSections == NowSection.defaults)
        #expect(settings.boardSections.prefix(3) == [.agents, .vitals, .busy])
        #expect(settings.boardShortcuts == [.clean, .apps, .health])
        #expect(CareShortcut.activity.destination == .running)
        settings.moveSection(.limits, by: -1)
        settings.moveSection(.agents, by: -1)
        #expect(settings.nowSections.first == .agents)
        settings.setSection(.busy, shown: false)
        #expect(!settings.nowSections.contains(.busy))
        settings.setSection(.busy, shown: true)
        #expect(settings.nowSections == [.agents, .vitals, .busy, .playing, .limits, .ports, .shortcuts])
        #expect(SettingsStore(defaults: defaults).nowSections == settings.nowSections)
    }

    @Test func legacyLayoutKeepsOrderAndHiddenSectionsAcrossEdits() {
        let name = "clove.now-layout.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "nowShortcutsIntroduced")
        defaults.set(true, forKey: "nowPlayingIntroduced")
        defaults.set(["busy", "retired", "shortcuts", "busy", "agents"], forKey: "nowSections")
        defaults.set(["flushDNS", "flushDNS", "old", "clean", "apps", "health", "optimize"], forKey: "nowShortcuts")
        let settings = SettingsStore(defaults: defaults)
        #expect(settings.boardSections == [.busy, .shortcuts, .agents])
        #expect(settings.boardShortcuts == [.flushDNS, .clean, .apps, .health, .optimize])
        settings.moveSection(.agents, by: -1)
        settings.setShortcut(.health, shown: false)
        let reopened = SettingsStore(defaults: defaults)
        #expect(reopened.nowSections == [.busy, .agents, .shortcuts])
        #expect(reopened.nowShortcuts == [.flushDNS, .clean, .apps, .optimize])
        defaults.set([], forKey: "nowSections")
        defaults.set([], forKey: "nowShortcuts")
        let empty = SettingsStore(defaults: defaults)
        #expect(empty.boardSections.isEmpty)
        #expect(empty.boardShortcuts.isEmpty)
    }

    @Test func savedLayoutsGetNowPlayingOnce() {
        let name = "clove.now-layout.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "nowShortcutsIntroduced")
        defaults.set(["agents", "busy", "limits", "ports"], forKey: "nowSections")
        let settings = SettingsStore(defaults: defaults)
        #expect(settings.boardSections == [.agents, .busy, .playing, .limits, .ports])
        #expect(SettingsStore(defaults: defaults).boardSections == settings.boardSections)
        settings.setSection(.playing, shown: false)
        #expect(SettingsStore(defaults: defaults).boardSections == [.agents, .busy, .limits, .ports])
    }

    @Test func nowPlayingReadsTheHelpersLines() {
        let track = NowPlayingTrack.parse(#"{"title":"Song \"A\"","artist":null,"app":"com.apple.Music","isPlaying":true}"#)
        #expect(track == NowPlayingTrack(title: "Song \"A\"", artist: nil, app: "com.apple.Music", isPlaying: true))
        #expect(NowPlayingTrack.parse("{}") == nil)
        #expect(NowPlayingTrack.parse(#"{"title":"","isPlaying":false}"#) == nil)
        #expect(NowPlayingTrack.parse("execution error") == nil)
    }

    @Test func nowPlayingPillCountsAsHiddenOnlyWhenTurnedOff() {
        let id = LiveActivities.nowPlayingID
        #expect(LiveActivities.isNowPlayingHidden(in: [id: 0]))
        #expect(!LiveActivities.isNowPlayingHidden(in: [id: 1]))
        #expect(!LiveActivities.isNowPlayingHidden(in: ["other": 0]))
        #expect(!LiveActivities.isNowPlayingHidden(in: nil))
    }

    @Test func historyStartsEmptyAndWrapsInSampleOrder() {
        var history = NowHistory()
        #expect(history.samples.isEmpty)
        for index in 0...44 {
            history.append(CareVitals(cpu: Double(index), memory: 55, pressure: .normal))
            #expect(history.samples.count == min(index + 1, NowHistory.capacity))
            #expect(history.samples.last?.cpu == Double(index))
        }
        let before = history.samples
        #expect(before.map(\.cpu) == (25...44).map(Double.init))
        history.append(CareVitals(cpu: .nan, memory: 55, pressure: .normal))
        #expect(history.samples == before)
        history.append(before.last!)
        #expect(history.samples.suffix(2).map(\.cpu) == [44, 44])
    }

    @Test func portRowsIgnoreUnrelatedSamplesButReflectChanges() {
        func ports(_ port: Int, memory: Int64) -> NowPorts {
            let server = RunningProcess(pid: 13, kind: .devServer, name: "node", startedBy: nil,
                                        command: "node server.js", startedAt: .now, memoryBytes: memory,
                                        ports: [port], folder: nil)
            return NowPorts(servers: [server], appPorts: [])
        }
        #expect(ports(3000, memory: 10) == ports(3000, memory: 20))
        #expect(ports(3000, memory: 10) != ports(4000, memory: 10))
    }

    @Test func topAppsWaitForRatesAndExcludeClove() {
        func app(_ cpu: Double, own: Bool = false) -> AppActivity {
            AppActivity(id: "\(cpu)", kind: .command, name: "Test", rootPID: 1, cpu: cpu,
                        memoryBytes: 0, members: [], processCount: 1, isClove: own)
        }
        #expect(LiveTopApps.busiest([app(0)]).isEmpty)
        #expect(LiveTopApps.busiest([app(100, own: true), app(12), app(6), app(2)]).map(\.cpu) == [12, 6])
    }

    @Test func portsMakeRoomForAgents() {
        #expect([0, 1, 2, 3].map(ServerList.restingRows) == [3, 3, 2, 1])
    }
}
