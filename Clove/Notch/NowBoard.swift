import SwiftUI

struct NowBoard: View {
    @Environment(AppModel.self) private var model
    @Environment(NotchModel.self) private var notch

    var body: some View {
        let settings = model.settings
        let sections = settings.boardSections
        let showsPorts = sections.contains(.ports)
        // The process scanner also publishes when only CPU times changed.
        // Compare just the rows the board displays before rebuilding its UI.
        NowContent(
            sections: sections,
            sessions: Array(notch.agents.sessions.prefix(3)),
            ports: NowPorts(
                servers: showsPorts ? model.running.items(of: .devServer).filter(settings.showsInNow) : [],
                appPorts: showsPorts ? AppPortGroup.groups(model.running.items(of: .appPort).filter(settings.showsInNow)) : []
            ),
            mcp: sections.contains(.elsewhere) ? model.running.items(of: .mcpServer).count : 0,
            containers: sections.contains(.elsewhere) ? model.containers.running.count : 0,
            playing: sections.contains(.playing) ? NowPlayingStore.shared.track : nil,
            shortcuts: settings.boardShortcuts,
            showsLimits: sections.contains(.limits) && settings.showsUsageLimits && UsageLimitsCard.isShown(model)
        )
        .equatable()
        .task(id: sections.contains(.playing)) {
            if sections.contains(.playing) { await NowPlayingStore.shared.watch() }
        }
    }
}

private struct NowContent: View, Equatable {
    let sections: [NowSection]
    let sessions: [AgentSession]
    let ports: NowPorts
    let mcp: Int
    let containers: Int
    let playing: NowPlayingTrack?
    let shortcuts: [CareShortcut]
    let showsLimits: Bool

    var body: some View {
        let visible = sections.filter { section in
            switch section {
            case .agents: !sessions.isEmpty
            case .ports: !ports.servers.isEmpty || !ports.appPorts.isEmpty
            case .limits: showsLimits
            case .elsewhere: mcp + containers > 0
            case .playing: playing != nil
            case .vitals, .busy: true
            case .shortcuts: !shortcuts.isEmpty
            }
        }
        NowStack(sections: visible) { section in
            Group {
                switch section {
                case .agents: AgentRows(sessions: sessions)
                case .ports: ServerList(servers: ports.servers, appPorts: ports.appPorts, restingRows: ServerList.restingRows(agents: sessions.count + (playing == nil ? 0 : 1)))
                case .limits: UsageLimitsCard()
                case .playing: if let playing { NowPlayingRow(track: playing) }
                case .busy: LiveTopApps()
                case .elsewhere: RunningCounts(mcp: mcp, containers: containers)
                case .vitals: LiveMeters()
                case .shortcuts: ShortcutStrip(shortcuts: shortcuts)
                }
            }
            .contextMenu { SectionMenu(section: section) }
        }
    }
}

/// One inset and one rhythm for live data and the layout preview. The
/// separately configurable activity rows share a section when adjacent.
struct NowStack<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sections: [NowSection]
    @ViewBuilder let content: (NowSection) -> Content

    var body: some View {
        VStack(spacing: 0) {
            if sections.isEmpty {
                Label("All quiet", systemImage: "moon.zzz")
                    .prose(13, .medium)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            ForEach(sections) { section in
                VStack(spacing: 0) {
                    if let index = sections.firstIndex(of: section), index > 0 {
                        let previous = sections[index - 1]
                        if section == .busy && previous == .vitals || section == .vitals && previous == .busy {
                            Color.clear.frame(height: Metrics.islandGap)
                        } else {
                            IslandHairline().padding(.vertical, Metrics.islandGap)
                        }
                    }
                    content(section)
                }
            }
        }
        .islandPadding()
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: sections)
    }
}

/// The one line that separates things in the island.
struct IslandHairline: View {
    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.15))
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

extension View {
    /// The same edges on every tab. Content brings no padding of its own, so
    /// its ink is what lines up.
    func islandPadding() -> some View {
        padding(EdgeInsets(top: Metrics.islandGap, leading: Metrics.islandInset, bottom: Metrics.islandInset, trailing: Metrics.islandInset))
    }

    /// A row's hover fill and hit area reach past its content, into the space
    /// around it, so they never move the content off the island's inset.
    func islandFill(_ opacity: Double) -> some View {
        background {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.primary.opacity(opacity))
                .padding(.horizontal, -8)
                .padding(.vertical, -4)
        }
        .contentShape(Rectangle().inset(by: -4))
    }
}

struct NowButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .islandFill(configuration.isPressed ? 0.12 : hovered ? 0.065 : 0)
            .onHover { hovered = $0 }
    }
}

private struct RunningCounts: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    let mcp: Int
    let containers: Int

    var body: some View {
        Button {
            openInClove(model, .running, closePanel: closePanel)
        } label: {
            HStack(spacing: 6) {
                if mcp > 0 {
                    Label("\(mcp) MCP server\(mcp == 1 ? "" : "s")", systemImage: "server.rack")
                }
                if containers > 0 {
                    Label("\(containers) container\(containers == 1 ? "" : "s")", systemImage: "shippingbox")
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
            }
            .labelStyle(NowCompactLabelStyle())
            .prose(11.5, .medium)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(height: 16)
        }
        .buttonStyle(NowButtonStyle())
        .help("Show everything running in Activity")
    }
}

private struct NowCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 10, weight: .semibold))
            configuration.title
        }
        .padding(.trailing, 6)
    }
}

/// Right-click a section: hide it, or move it up or down the board.
private struct SectionMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let section: NowSection

    var body: some View {
        let settings = model.settings
        let index = settings.boardSections.firstIndex(of: section) ?? 0
        if index > 0 {
            Button("Move \(section.title) Up", systemImage: "arrow.up") {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { settings.moveSection(section, by: -1) }
            }
        }
        if index < settings.boardSections.count - 1 {
            Button("Move \(section.title) Down", systemImage: "arrow.down") {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { settings.moveSection(section, by: 1) }
            }
        }
        Button("Hide \(section.title)", systemImage: "eye.slash") {
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { settings.setSection(section, shown: false) }
        }
        Divider()
        Button("Customize Now…", systemImage: "slider.horizontal.3") {
            NSApp.activate()
            SettingsOpener.openNow()
        }
    }
}

// MARK: - Agent

struct AgentRows: View {
    let sessions: [AgentSession]

    var body: some View {
        VStack(spacing: Metrics.islandGap) {
            ForEach(sessions) { session in
                AgentRow(session: session)
            }
        }
    }
}

/// A conversation stays two lines tall through thinking, edits and completion.
private struct AgentRow: View {
    @Environment(\.closePanel) private var closePanel
    let session: AgentSession

    var body: some View {
        Button {
            closePanel()
            AgentReveal.show(session)
        } label: {
            HStack(spacing: 10) {
                AgentAppIcon(session: session, size: 30)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title ?? session.project).display(13)
                    HStack(spacing: 5) {
                        Text(detail)
                            .truncationMode(.middle)
                        if let change = session.change, session.state == .working {
                            if change.added > 0 {
                                Text("+\(change.added)").foregroundStyle(Palette.mint).fixedSize()
                            }
                            if change.removed > 0 {
                                Text("−\(change.removed)").foregroundStyle(Palette.Vivid.red).fixedSize()
                            }
                        }
                    }
                    .prose(11.5)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                mark
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
            }
            .lineLimit(1)
            .monospacedDigit()
            .frame(height: 34)
        }
        .buttonStyle(NowButtonStyle())
        .help("\(status) · \(detail)")
        .accessibilityLabel([session.agent.title, session.title, detail, status].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens the conversation in \(session.host?.name ?? "its app")")
    }

    /// Where it stands, as one shape. The tooltip and VoiceOver have the word.
    @ViewBuilder
    private var mark: some View {
        switch session.state {
        case .working where session.awaitsBackground:
            Image(systemName: "hourglass").foregroundStyle(.secondary)
        case .working:
            Circle().fill(Palette.mint).frame(width: 7, height: 7)
        case .finished where session.asksQuestion:
            Image(systemName: "questionmark.bubble.fill").foregroundStyle(Palette.Vivid.blue)
        case .finished:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.mint)
        case .interrupted:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.Vivid.yellow)
        }
    }

    private var status: String {
        switch session.state {
        case .working: session.awaitsBackground ? "Waiting" : "Working"
        case .finished: session.asksQuestion ? "Question" : "Done"
        case .interrupted: "Stopped"
        }
    }

    private var detail: String {
        let work: String
        if session.state != .working {
            work = session.failure ?? session.summary ?? session.statusText
        } else if session.currentStep == nil, !session.backgroundJobs.isEmpty {
            let count = session.backgroundJobs.count
            work = "\(count) background task\(count == 1 ? "" : "s")"
        } else {
            work = session.statusText
        }
        var parts = [session.title == nil ? session.agent.title : session.project, work]
        if let change = session.change, session.state == .working, !work.contains(change.name) {
            parts.append(change.name)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Servers

/// A scan recalculates memory and start time even when the ports are
/// unchanged. Neither value appears here or participates in a row action.
struct NowPorts: Equatable {
    let servers: [RunningProcess]
    let appPorts: [AppPortGroup]

    static func == (lhs: Self, rhs: Self) -> Bool {
        func sameRow(_ a: RunningProcess, _ b: RunningProcess) -> Bool {
            a.pid == b.pid && a.name == b.name && a.folder == b.folder && a.ports == b.ports && a.owner == b.owner
        }
        return lhs.servers.elementsEqual(rhs.servers, by: sameRow)
            && lhs.appPorts.elementsEqual(rhs.appPorts) { a, b in
                a.owner == b.owner && a.processes.elementsEqual(b.processes, by: sameRow)
            }
    }
}

struct ServerList: View {
    @State private var expanded = false
    let servers: [RunningProcess]
    let appPorts: [AppPortGroup]
    /// Rows before "Show more". Fewer when agents need the room, so the
    /// quick actions below stay in view.
    var restingRows = 3

    static func restingRows(agents: Int) -> Int { min(3, max(1, 4 - agents)) }

    var body: some View {
        let limit = expanded ? servers.count + appPorts.count : restingRows
        let hidden = servers.count + appPorts.count - restingRows
        VStack(alignment: .leading, spacing: 8) {
            ForEach(servers.prefix(limit)) { server in
                ServerRow(server: server)
            }
            ForEach(appPorts.prefix(max(0, limit - servers.count))) { group in
                AppPortRow(group: group)
            }
            if hidden > 0 {
                Button {
                    expanded.toggle()
                } label: {
                    Label(expanded ? "Show fewer" : "Show \(hidden) more", systemImage: expanded ? "chevron.up" : "chevron.down")
                        .prose(11, .medium)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 16)
                }
                .buttonStyle(NowButtonStyle())
            }
        }
    }
}

/// Every port one app holds, as one row: Logi Options+ keeps four.
struct AppPortGroup: Identifiable, Hashable {
    let owner: PortOwner
    let processes: [RunningProcess]

    var id: String { owner.key }
    var ports: [Int] { Array(Set(processes.flatMap(\.ports))).sorted() }
    /// The programs behind the ports, when they say more than the app's name.
    var programs: [String] {
        var seen: Set<String> = []
        return processes.map(\.name).filter { $0 != owner.name && seen.insert($0).inserted }
    }

    static func groups(_ processes: [RunningProcess]) -> [AppPortGroup] {
        var order: [String] = []
        var byKey: [String: (PortOwner, [RunningProcess])] = [:]
        for process in processes {
            guard let owner = process.owner else { continue }
            if byKey[owner.key] == nil { order.append(owner.key); byKey[owner.key] = (owner, []) }
            byKey[owner.key]?.1.append(process)
        }
        return order.compactMap { key in byKey[key].map { AppPortGroup(owner: $0.0, processes: $0.1) } }
    }
}

/// A port an app holds: whose it is, so `:7265` stops being a mystery.
private struct AppPortRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    let group: AppPortGroup
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let ports = group.ports
        HStack(spacing: 8) {
            OwnerIcon(owner: group.owner)
            Text(ports.prefix(3).map { ":\($0)" }.joined(separator: " ") + (ports.count > 3 ? " +\(ports.count - 3)" : ""))
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
                .fixedSize()
            Text(([group.owner.name] + group.programs.prefix(1)).joined(separator: " · "))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                if group.owner.name == "AirPlay Receiver" {
                    Button("Free") {
                        closePanel()
                        SystemSettingsLink.openAirPlay()
                    }
                    .buttonStyle(NotchPillButtonStyle(isProminent: false))
                    .help("Turn off AirPlay Receiver in System Settings to free :5000 and :7000")
                }
                Button("Hide", systemImage: "eye.slash") {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { model.settings.hidePorts(of: group.owner) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(NotchPillButtonStyle(isProminent: false))
                .help("Stop listing \(group.owner.name)'s ports here. Settings brings them back.")
            }
            .opacity(isHovered ? 1 : 0)
            .disabled(!isHovered)
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(height: 24)
        .islandFill(isHovered ? 0.065 : 0)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(help)
        .contextMenu {
            ForEach(ports, id: \.self) { port in
                Button("Copy localhost:\(port)") { Pasteboard.copy("localhost:\(port)") }
            }
            Divider()
            if let path = group.owner.bundlePath, !group.owner.isSystem {
                Button("Show \(group.owner.name)") {
                    closePanel()
                    NSWorkspace.shared.openApplication(at: URL(filePath: path), configuration: .init())
                }
            }
            Button("Show in Activity") {
                openInClove(model, .running, closePanel: closePanel) {
                    model.running.selection = group.processes.first?.pid
                }
            }
            Button("Hide \(group.owner.name)'s Ports") {
                model.settings.hidePorts(of: group.owner)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(group.owner.name) listening on \(ports.map { "port \($0)" }.joined(separator: ", "))")
        .accessibilityAction(named: "Hide ports") { model.settings.hidePorts(of: group.owner) }
    }

    private var help: String {
        if group.owner.name == "AirPlay Receiver" {
            return "macOS listens here for AirPlay. Turn off AirPlay Receiver in System Settings if a dev server needs :5000 or :7000."
        }
        return group.owner.isSystem ? "Part of macOS" : "\(group.owner.name) keeps this port open for itself"
    }
}

/// The owning app's icon, or a gear for parts of macOS without one.
private struct OwnerIcon: View {
    let owner: PortOwner

    var body: some View {
        Group {
            if let path = owner.bundlePath {
                Image(nsImage: AppIconCache.icon(path))
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
}

/// NSWorkspace builds a fresh image on every call. Reuse it across samples.
@MainActor
enum AppIconCache {
    private static var icons: [String: NSImage] = [:]

    static func icon(_ path: String) -> NSImage {
        if let icon = icons[path] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons[path] = icon
        return icon
    }
}

enum SystemSettingsLink {
    /// General › AirDrop & Handoff, where AirPlay Receiver lives.
    @MainActor
    static func openAirPlay() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum Pasteboard {
    @MainActor
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct ServerRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closePanel) private var closePanel
    let server: RunningProcess
    @State private var isHovered = false

    var body: some View {
        let stopping = model.running.stopping.contains(server.pid)

        HStack(spacing: 8) {
            Circle()
                .fill(stopping ? Palette.Vivid.yellow : Palette.mint)
                .frame(width: 6, height: 6)
            Text(server.ports.first.map { ":\($0)" } ?? server.name)
                .font(.system(size: 12, weight: .semibold))
            Text([server.name, server.folder?.lastPathComponent].compactMap(\.self).joined(separator: " · "))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 6)
            Button("Stop", systemImage: "stop.fill") { model.running.stop(server) }
                .labelStyle(.iconOnly)
                .help("Stop \(server.name)")
                .buttonStyle(NotchPillButtonStyle(isProminent: false))
                .opacity(isHovered && !stopping ? 1 : 0)
                .disabled(!isHovered || stopping)
                .accessibilityLabel("Stop \(server.name)")
            if let url = server.localURL {
                Button("Open", systemImage: "arrow.up.right") {
                    closePanel()
                    NSWorkspace.shared.open(url)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(NotchPillButtonStyle(isProminent: true))
                .help("Open \(url.absoluteString)")
                .accessibilityLabel("Open \(server.name) at \(url.absoluteString)")
            }
        }
        .lineLimit(1)
        .monospacedDigit()
        .frame(height: 24)
        .islandFill(isHovered ? 0.065 : 0)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .contextMenu {
            if let url = server.localURL {
                Button("Copy \(url.absoluteString)") { Pasteboard.copy(url.absoluteString) }
            }
            if let folder = server.folder {
                Button("Reveal \(folder.lastPathComponent) in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                }
            }
            Button("Show in Activity") {
                openInClove(model, .running, closePanel: closePanel) {
                    model.running.selection = server.pid
                }
            }
            Divider()
            Button("Stop") { model.running.stop(server) }
        }
    }
}

/// A small capsule button for the island's dark surface.
struct NotchPillButtonStyle: ButtonStyle {
    var isProminent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(isProminent ? Color.primary : Color.secondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(Color.primary.opacity(isProminent ? 0.14 : 0.07), in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
