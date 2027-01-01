import AppKit
import SwiftUI
import Testing
@testable import Clove

/// Capture the production rows and material without starting any watchers.
/// Run with TEST_RUNNER_CLOVE_NOW_SNAPSHOT_DIR pointing at a local directory.
@MainActor
struct NowBoardSnapshots {
    @Test func render() async throws {
        guard let path = ProcessInfo.processInfo.environment["CLOVE_NOW_SNAPSHOT_DIR"] else { return }
        let directory = URL(filePath: path)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suite = "clove.now-snapshots.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        settings.shotputTab = false
        settings.panelBlock = .now
        let model = AppModel(settings: settings)

        var idleHeight: CGFloat?
        for state in State.allCases {
            for light in [true, false] {
                let board = fixture(state, light: light)
                    .environment(model)
                    .environment(\.colorScheme, .dark)
                let host = NSHostingView(rootView: board)
                let size = host.fittingSize
                #expect(size.height <= NotchModel.fittedHeight + 32 + 46)
                if [.starting, .idle, .busy].contains(state) {
                    if let idleHeight { #expect(size.height == idleHeight) }
                    idleHeight = size.height
                }
                let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                                      backing: .buffered, defer: false)
                window.appearance = NSAppearance(named: .darkAqua)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(100))
                host.layoutSubtreeIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let data = try #require(bitmap.representation(using: .png, properties: [:]))
                let filename = "\(state.rawValue)-\(light ? "light" : "dark").png"
                try data.write(to: directory.appending(path: filename))
                window.contentView = nil
            }
        }
    }

    private enum State: String, CaseIterable {
        case starting, idle, agent, team, busy, custom
    }

    private func fixture(_ state: State, light: Bool) -> some View {
        let sessions = state == .team ? agents : state == .agent ? Array(agents.prefix(1)) : []
        let sections = NowSection.defaults.filter {
            switch $0 {
            case .agents: !sessions.isEmpty
            case .ports: state == .team || state == .custom
            case .playing: state == .agent || state == .team
            case .vitals, .busy, .shortcuts: true
            case .limits, .elsewhere: false
            }
        }
        let shape = NotchShape(topRadius: 10, bottomRadius: 26)
        return VStack(spacing: 0) {
            PanelTabStrip(gap: 190).frame(height: 32)
            NowStack(sections: sections) { section in
                switch section {
                case .agents: AgentRows(sessions: sessions)
                case .ports: ServerList(servers: state == .custom ? Array(servers.prefix(1)) : servers, appPorts: [],
                                              restingRows: ServerList.restingRows(agents: sessions.count + (sections.contains(.playing) ? 1 : 0)))
                case .vitals: ActivityMeters(samples: readings(state))
                case .busy: TopApps(groups: apps(state))
                case .playing: NowPlayingRow(track: NowPlayingTrack(title: "Midnight City", artist: "M83", app: "com.apple.Safari", isPlaying: true))
                case .shortcuts: ShortcutStrip(shortcuts: state == .custom ? CareShortcut.allCases : CareShortcut.defaults)
                case .limits, .elsewhere: EmptyView()
                }
            }
        }
        .frame(width: NotchModel.panelWidth)
        .padding(.horizontal, 10)
        .background {
            // The window server cannot composite glass offscreen. Render
            // the real contrast layer directly over each backdrop instead.
            IslandShadow(shape: shape, opacity: 0.32, radius: 22, y: 10)
            LiquidGlass(shape: shape, tint: light ? 0 : 1, camera: CGSize(width: 190, height: 32))
                .overlay(alignment: .bottom) {
                    IslandGlow(colors: sessions.first?.glowColors ?? LiveIslandGlow.resting, isCard: false)
                }
                .clipShape(shape)
        }
        .overlay(alignment: .top) {
            NotchShape(topRadius: 5, bottomRadius: 10).fill(.black).frame(width: 200, height: 32)
        }
        .padding(.horizontal, 50)
        .padding(.bottom, 46)
        .background(light ? Color(white: 0.98) : Color(hex: 0x202934))
    }

    private var agents: [AgentSession] {
        ["Polish the onboarding flow", "Fix search indexing", "Review the billing migration and verify the new checkout"].enumerated().map { index, title in
            AgentSession(id: title, agent: index == 1 ? .codex : .claude,
                         folder: URL(filePath: ["/studio", "/docs", "/payments"][index]),
                         title: title, state: .working,
                         steps: [.init(id: "step", verb: ["Edit", "Run", "Read"][index],
                                       target: ["Welcome.swift", "swift test", "CheckoutService.swift"][index], isDone: false)],
                         change: index == 0 ? .init(name: "Welcome.swift", added: 12, removed: 3) : nil,
                         summary: nil, updatedAt: .now)
        }
    }

    private var servers: [RunningProcess] {
        ["vite", "node"].enumerated().map { index, name in
            RunningProcess(pid: Int32(index + 1), kind: .devServer, name: name, startedBy: nil,
                           command: name, startedAt: .now, memoryBytes: 100, ports: [index == 0 ? 5173 : 3000],
                           folder: URL(filePath: index == 0 ? "/studio" : "/docs"))
        }
    }

    private func readings(_ state: State) -> [CareVitals] {
        if state == .starting { return [] }
        if state == .custom { return [CareVitals(cpu: 100, memory: 0, pressure: .normal)] }
        let cpu = state == .busy
            ? [11, 20, 12, 17, 56, 80, 43, 66, 55, 87, 70, 84, 95, 68, 84, 90, 59, 66, 89, 94]
            : [10, 20, 12, 17, 46, 38, 23, 7, 12, 17, 50, 34, 25, 8, 14, 10, 9, 16, 8, 12]
        return cpu.enumerated().map { index, value in
            CareVitals(cpu: Double(value), memory: Double((state == .busy ? 78 : 53) + index / 2),
                       pressure: state == .busy ? .warn : .normal)
        }
    }

    private func apps(_ state: State) -> [AppActivity] {
        if state == .starting { return [] }
        if state == .custom {
            return [AppActivity(id: "build", kind: .command, name: "swift build", rootPID: 1,
                                cpu: 1052, memoryBytes: 0, members: [], processCount: 1, isClove: false)]
        }
        let busy = state == .busy
        return ["Xcode", "Safari"].enumerated().map { index, name in
            AppActivity(id: name, kind: .app(bundlePath: "/Applications/\(name).app", bundleID: nil),
                        name: busy && index == 1 ? "Safari Web Content (Development)" : name,
                        rootPID: Int32(index + 1), cpu: (busy ? [624.0, 144] : [8.2, 4.5])[index],
                        memoryBytes: 0, members: [], processCount: 1, isClove: false)
        }
    }
}
