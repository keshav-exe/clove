import Foundation
import Observation

@MainActor
@Observable
final class SettingsStore {
    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.onboarded) }
    }

    /// With every window closed, Clove leaves the Dock and carries on in the
    /// notch or menu bar.
    var hideDockIcon: Bool {
        didSet { defaults.set(hideDockIcon, forKey: Keys.hideDockIcon) }
    }

    var keepPanelOnTop: Bool {
        didSet { defaults.set(keepPanelOnTop, forKey: Keys.keepPanelOnTop) }
    }

    var includePlugins: Bool {
        didSet { defaults.set(includePlugins, forKey: Keys.includePlugins) }
    }

    var includeProjects: Bool {
        didSet { defaults.set(includeProjects, forKey: Keys.includeProjects) }
    }

    var customProjectRoots: [String] {
        didSet { defaults.set(customProjectRoots, forKey: Keys.customProjectRoots) }
    }

    var hotKeyEnabled: Bool {
        didSet { defaults.set(hotKeyEnabled, forKey: Keys.hotKeyEnabled) }
    }

    var hotKey: KeyChord? {
        didSet { save(hotKey, forKey: Keys.hotKey) }
    }

    /// The launcher's own shortcut. Nil turns it off.
    var searchHotKey: KeyChord? {
        didSet { save(searchHotKey, forKey: Keys.searchHotKey) }
    }

    /// Snaps another window beside the one you're in. Nil turns it off.
    var snapHotKey: KeyChord? {
        didSet { save(snapHotKey, forKey: Keys.snapHotKey) }
    }

    /// Dragging the edge of a snapped window resizes the ones beside it.
    var snapLinksWindows: Bool {
        didSet { defaults.set(snapLinksWindows, forKey: Keys.snapLinksWindows) }
    }

    var windowArrangements: [SavedArrangement] {
        didSet { defaults.set(try? JSONEncoder().encode(windowArrangements), forKey: Keys.windowArrangements) }
    }

    /// How often each launcher result was picked, so favourites rise.
    var launcherPicks: [String: Int] {
        didSet { defaults.set(launcherPicks, forKey: Keys.launcherPicks) }
    }

    var pinnedPanelFrame: String? {
        didSet { defaults.set(pinnedPanelFrame, forKey: Keys.pinnedPanelFrame) }
    }

    /// Group names created before any skill was added.
    var savedGroupNames: [String] {
        didSet { defaults.set(savedGroupNames, forKey: Keys.savedGroupNames) }
    }

    /// Where Clove lives: in the notch, or as a menu bar icon.
    var accessMode: AccessMode {
        didSet { defaults.set(accessMode.rawValue, forKey: Keys.accessMode) }
    }

    /// False until someone (or onboarding) picked a mode; upgraders from the
    /// menu bar era start here.
    var hasChosenAccessMode: Bool {
        defaults.object(forKey: Keys.accessMode) != nil
    }

    /// Clove's icon and menu while it lives in the notch. Menu bar mode always has them.
    var menuBarIcon: Bool {
        didSet { defaults.set(menuBarIcon, forKey: Keys.menuBarIcon) }
    }

    var showsMenuBarIcon: Bool { accessMode == .menuBar || menuBarIcon }

    /// The number beside the menu bar icon.
    var menuBarStat: MenuBarStat {
        didSet { defaults.set(menuBarStat.rawValue, forKey: Keys.menuBarStat) }
    }

    /// An arrow in the menu bar that hides the icons left of its divider.
    var menuBarHidesIcons: Bool {
        didSet { defaults.set(menuBarHidesIcons, forKey: Keys.menuBarHidesIcons) }
    }

    /// Clove tools with their own menu bar icon, left to right.
    var menuBarShortcuts: [MenuBarShortcut] {
        didSet { defaults.set(menuBarShortcuts.map(\.rawValue), forKey: Keys.menuBarShortcuts) }
    }

    /// Hovering the notch opens a glance at what's live.
    var notchOpensOnHover: Bool {
        didSet { defaults.set(notchOpensOnHover, forKey: Keys.notchOpensOnHover) }
    }

    /// The open island turns to Liquid Glass below the notch, instead of solid black.
    var notchGlass: Bool {
        didSet { defaults.set(notchGlass, forKey: Keys.notchGlass) }
    }

    /// The open island's glass follows the Clear/Tinted slider in the
    /// system's Appearance settings.
    var notchGlassFollowsSystem: Bool {
        didSet { defaults.set(notchGlassFollowsSystem, forKey: Keys.notchGlassFollowsSystem) }
    }

    /// The island's own tint when it doesn't follow the system: 0 is clear,
    /// 1 is tinted, the same way round as the system's slider.
    var notchGlassTint: Double {
        didSet { defaults.set(notchGlassTint, forKey: Keys.notchGlassTint) }
    }

    /// The tint the island uses right now. The system's value is read when the
    /// island draws, so changing it in Appearance shows the next time it opens.
    var glassTint: Double {
        guard notchGlassFollowsSystem else { return notchGlassTint }
        // The app's standard defaults search the global domain, where the system keeps it.
        let system = UserDefaults.standard.object(forKey: "NSGlassTintAmount") as? Double
        return min(max(system ?? 0, 0), 1)
    }

    /// Midway, for when you first stop following the system.
    static let defaultGlassTint = 0.5

    /// The notch grows for a moment when an agent finishes a turn.
    var notchAgentMoments: Bool {
        didSet { defaults.set(notchAgentMoments, forKey: Keys.notchAgentMoments) }
    }

    /// Shotput, when it's installed, has a tab of its own in the island and
    /// leaves the notch to Clove.
    var shotputTab: Bool {
        didSet { defaults.set(shotputTab, forKey: Keys.shotputTab) }
    }

    /// Agents at work show beside the notch, or in the floating island.
    var notchShowsAgents: Bool {
        didSet { defaults.set(notchShowsAgents, forKey: Keys.notchShowsAgents) }
    }

    /// The mark in the notch's right ear while one agent works.
    var agentMark: AgentMark {
        didSet { defaults.set(agentMark.rawValue, forKey: Keys.agentMark) }
    }

    /// Which display the island lives on.
    var islandPlacement: NotchGeometry.Placement {
        didSet { defaults.set(islandPlacement.rawValue, forKey: Keys.islandPlacement) }
    }

    /// ...when an agent starts a task you sent it.
    var notchAgentStartMoments: Bool {
        didSet { defaults.set(notchAgentStartMoments, forKey: Keys.notchAgentStartMoments) }
    }

    /// ...when a dev server starts or stops.
    var notchServerMoments: Bool {
        didSet { defaults.set(notchServerMoments, forKey: Keys.notchServerMoments) }
    }

    /// ...when the disk runs low.
    var notchStorageMoments: Bool {
        didSet { defaults.set(notchStorageMoments, forKey: Keys.notchStorageMoments) }
    }

    /// The Now board's sections, in order. Leaving one out hides it.
    var nowSections: [NowSection] {
        didSet { defaults.set(nowSections.map(\.rawValue), forKey: Keys.nowSections) }
    }

    /// The Mac care shortcuts the Now board's Shortcuts section shows, in order.
    var nowShortcuts: [CareShortcut] {
        didSet { defaults.set(nowShortcuts.map(\.rawValue), forKey: Keys.nowShortcuts) }
    }

    /// Which listening ports the Now board lists.
    var nowShowsDevServers: Bool {
        didSet { defaults.set(nowShowsDevServers, forKey: Keys.nowShowsDevServers) }
    }

    /// Ports apps keep open for themselves, like Raycast's on :7265.
    var nowShowsAppPorts: Bool {
        didSet { defaults.set(nowShowsAppPorts, forKey: Keys.nowShowsAppPorts) }
    }

    /// Ports macOS keeps open, like AirPlay Receiver on :5000 and :7000.
    var nowShowsSystemPorts: Bool {
        didSet { defaults.set(nowShowsSystemPorts, forKey: Keys.nowShowsSystemPorts) }
    }

    /// Apps whose ports you hid from the Now board, by `PortOwner.key`.
    var hiddenPortOwners: [String] {
        didSet { defaults.set(hiddenPortOwners, forKey: Keys.hiddenPortOwners) }
    }

    /// Claude, Codex and Cursor plan limits in the Now board. Off until asked for,
    /// since it reads each agent's sign-in and asks its servers.
    var showsUsageLimits: Bool {
        didSet { defaults.set(showsUsageLimits, forKey: Keys.showsUsageLimits) }
    }

    /// The limits invitation was answered, either way.
    var dismissedUsageLimitsOffer: Bool {
        didSet { defaults.set(dismissedUsageLimitsOffer, forKey: Keys.dismissedUsageLimitsOffer) }
    }

    /// ...when a Claude or Codex limit is nearly used up.
    var notchLimitMoments: Bool {
        didSet { defaults.set(notchLimitMoments, forKey: Keys.notchLimitMoments) }
    }

    /// The blocks in the menu bar panel, in the order their tiles sit.
    var panelBlocks: [PanelBlock] {
        didSet { defaults.set(panelBlocks.map(\.rawValue), forKey: Keys.panelBlocks) }
    }

    /// The block the panel opens on: the last one picked.
    var panelBlock: PanelBlock {
        didSet { defaults.set(panelBlock.rawValue, forKey: Keys.panelBlock) }
    }

    /// Groups pinned to the quick access panel for one-click filtering.
    var pinnedGroups: [String] {
        didSet { defaults.set(pinnedGroups, forKey: Keys.pinnedGroups) }
    }

    /// Last app version for which the user saw the What's New sheet.
    var lastSeenWhatsNewVersion: String? {
        didSet { defaults.set(lastSeenWhatsNewVersion, forKey: Keys.lastSeenWhatsNewVersion) }
    }

    /// Update the user dismissed until a newer version ships.

    /// Agents a skill from skills.sh is linked into when installed.
    var installTargets: Set<AgentTarget> {
        didSet { defaults.set(installTargets.map(\.rawValue).sorted(), forKey: Keys.installTargets) }
    }

    /// False when the system refused the shortcut, usually because another app owns it.
    var hotKeyIsRegistered = true
    var searchHotKeyIsRegistered = true
    var snapHotKeyIsRegistered = true

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Keys.onboarded)
        hideDockIcon = defaults.flag(Keys.hideDockIcon, default: true)
        keepPanelOnTop = defaults.flag(Keys.keepPanelOnTop, default: false)
        includePlugins = defaults.flag(Keys.includePlugins, default: true)
        includeProjects = defaults.flag(Keys.includeProjects, default: true)
        customProjectRoots = defaults.stringArray(forKey: Keys.customProjectRoots) ?? []
        hotKeyEnabled = defaults.flag(Keys.hotKeyEnabled, default: true)
        pinnedPanelFrame = defaults.string(forKey: Keys.pinnedPanelFrame)
        savedGroupNames = defaults.stringArray(forKey: Keys.savedGroupNames) ?? []
        pinnedGroups = defaults.stringArray(forKey: Keys.pinnedGroups) ?? []
        var blocks = (defaults.stringArray(forKey: Keys.panelBlocks) ?? []).compactMap(PanelBlock.init(rawValue:))
        // Sets saved before the notch get Now once; taking it out later sticks.
        if !defaults.bool(forKey: Keys.offeredNowBlock) {
            if !blocks.isEmpty, !blocks.contains(.now) {
                blocks.insert(.now, at: 0)
                // didSet doesn't run in init, so save it here.
                defaults.set(blocks.map(\.rawValue), forKey: Keys.panelBlocks)
            }
            defaults.set(true, forKey: Keys.offeredNowBlock)
        }
        panelBlocks = blocks.isEmpty ? PanelBlock.defaults : Array(blocks.prefix(PanelBlock.maxTabs))
        panelBlock = defaults.string(forKey: Keys.panelBlock).flatMap(PanelBlock.init(rawValue:)) ?? .skills
        notchOpensOnHover = defaults.flag(Keys.notchOpensOnHover, default: true)
        accessMode = defaults.string(forKey: Keys.accessMode).flatMap(AccessMode.init(rawValue:)) ?? .notch
        menuBarStat = defaults.string(forKey: Keys.menuBarStat).flatMap(MenuBarStat.init(rawValue:)) ?? .none
        menuBarIcon = defaults.flag(Keys.menuBarIcon, default: true)
        menuBarHidesIcons = defaults.flag(Keys.menuBarHidesIcons, default: false)
        menuBarShortcuts = (defaults.stringArray(forKey: Keys.menuBarShortcuts) ?? []).compactMap(MenuBarShortcut.init(rawValue:))
        notchGlass = defaults.flag(Keys.notchGlass, default: true)
        notchGlassFollowsSystem = defaults.flag(Keys.notchGlassFollowsSystem, default: true)
        notchGlassTint = (defaults.object(forKey: Keys.notchGlassTint) as? Double).map { min(max($0, 0), 1) } ?? Self.defaultGlassTint
        notchAgentMoments = defaults.flag(Keys.notchAgentMoments, default: true)
        notchAgentStartMoments = defaults.flag(Keys.notchAgentStartMoments, default: true)
        notchShowsAgents = defaults.flag(Keys.notchShowsAgents, default: true)
        shotputTab = defaults.flag(Keys.shotputTab, default: true)
        agentMark = defaults.string(forKey: Keys.agentMark).flatMap(AgentMark.init(rawValue:)) ?? .dot
        islandPlacement = defaults.string(forKey: Keys.islandPlacement).flatMap(NotchGeometry.Placement.init(rawValue:)) ?? .builtIn
        notchServerMoments = defaults.flag(Keys.notchServerMoments, default: true)
        notchStorageMoments = defaults.flag(Keys.notchStorageMoments, default: true)
        nowShowsDevServers = defaults.flag(Keys.nowShowsDevServers, default: true)
        var sections = defaults.stringArray(forKey: Keys.nowSections).map { $0.compactMap(NowSection.init(rawValue:)) } ?? NowSection.defaults
        // Boards saved before Shortcuts existed get it once, at the end; hiding it sticks.
        if !defaults.bool(forKey: Keys.nowShortcutsIntroduced) {
            if !sections.contains(.shortcuts) { sections.append(.shortcuts) }
            defaults.set(true, forKey: Keys.nowShortcutsIntroduced)
        }
        // Same for Now Playing, above the first section that follows it.
        // A board emptied on purpose stays empty.
        if !defaults.bool(forKey: Keys.nowPlayingIntroduced) {
            if !sections.isEmpty, !sections.contains(.playing) {
                let later = NowSection.allCases.drop { $0 != .playing }
                sections.insert(.playing, at: sections.firstIndex(where: later.contains) ?? sections.endIndex)
                defaults.set(sections.map(\.rawValue), forKey: Keys.nowSections)
            }
            defaults.set(true, forKey: Keys.nowPlayingIntroduced)
        }
        nowSections = sections
        nowShortcuts = defaults.stringArray(forKey: Keys.nowShortcuts).map { $0.compactMap(CareShortcut.init(rawValue:)) } ?? CareShortcut.defaults
        nowShowsAppPorts = defaults.flag(Keys.nowShowsAppPorts, default: true)
        nowShowsSystemPorts = defaults.flag(Keys.nowShowsSystemPorts, default: false)
        hiddenPortOwners = defaults.stringArray(forKey: Keys.hiddenPortOwners) ?? []
        showsUsageLimits = defaults.flag(Keys.showsUsageLimits, default: false)
        dismissedUsageLimitsOffer = defaults.flag(Keys.dismissedUsageLimitsOffer, default: false)
        notchLimitMoments = defaults.flag(Keys.notchLimitMoments, default: true)
        lastSeenWhatsNewVersion = defaults.string(forKey: Keys.lastSeenWhatsNewVersion)
        hotKey = Self.loadHotKey(Keys.hotKey, from: defaults, fallback: .default)
        searchHotKey = Self.loadHotKey(Keys.searchHotKey, from: defaults, fallback: .defaultSearch)
        snapHotKey = Self.loadHotKey(Keys.snapHotKey, from: defaults, fallback: .defaultSnap)
        snapLinksWindows = defaults.object(forKey: Keys.snapLinksWindows) as? Bool ?? true
        windowArrangements = defaults.data(forKey: Keys.windowArrangements).flatMap { try? JSONDecoder().decode([SavedArrangement].self, from: $0) } ?? []
        launcherPicks = defaults.dictionary(forKey: Keys.launcherPicks) as? [String: Int] ?? [:]
        installTargets = Self.loadInstallTargets(from: defaults)
    }

    var scanConfiguration: ScanConfiguration {
        ScanConfiguration.make(
            includePlugins: includePlugins,
            includeProjects: includeProjects,
            customRoots: customProjectRoots.map { URL(filePath: $0) }
        )
    }

    func addProjectRoot(_ url: URL) {
        let path = url.path(percentEncoded: false)
        guard !customProjectRoots.contains(path) else { return }
        customProjectRoots.append(path)
    }

    /// Whether the Now board lists a port, by your choices in Settings.
    func showsInNow(_ process: RunningProcess) -> Bool {
        if let owner = process.owner, hiddenPortOwners.contains(owner.key) { return false }
        switch process.kind {
        case .devServer: return nowShowsDevServers
        case .appPort: return process.owner?.isSystem == true ? nowShowsSystemPorts : nowShowsAppPorts
        case .agent, .mcpServer: return false
        }
    }

    func hidePorts(of owner: PortOwner) {
        guard !hiddenPortOwners.contains(owner.key) else { return }
        hiddenPortOwners.append(owner.key)
    }

    func removeProjectRoot(_ path: String) {
        customProjectRoots.removeAll { $0 == path }
    }

    private func save(_ chord: KeyChord?, forKey key: String) {
        let data = chord.flatMap { try? JSONEncoder().encode($0) }
        // Empty means cleared, which isn't the same as never set.
        defaults.set(data ?? Data(), forKey: key)
    }

    /// Defaults to every agent that already has a folder in the home directory.
    private static func loadInstallTargets(from defaults: UserDefaults) -> Set<AgentTarget> {
        if let saved = defaults.stringArray(forKey: Keys.installTargets) {
            return Set(saved.compactMap(AgentTarget.init(rawValue:)))
        }
        let present = AgentTarget.allCases.filter { target in
            let agentHome = target.folder().deletingLastPathComponent()
            return FileManager.default.fileExists(atPath: agentHome.path(percentEncoded: false))
        }
        return present.isEmpty ? [.claude] : Set(present)
    }

    private static func loadHotKey(_ key: String, from defaults: UserDefaults, fallback: KeyChord) -> KeyChord? {
        guard let object = defaults.object(forKey: key) else {
            return fallback
        }
        guard let data = object as? Data, !data.isEmpty else {
            return nil
        }
        return try? JSONDecoder().decode(KeyChord.self, from: data)
    }

    private enum Keys {
        static let onboarded = "hasCompletedOnboarding"
        static let hideDockIcon = "hideDockIcon"
        static let keepPanelOnTop = "keepPanelOnTop"
        static let includePlugins = "includePlugins"
        static let includeProjects = "includeProjects"
        static let customProjectRoots = "customProjectRoots"
        static let hotKeyEnabled = "hotKeyEnabled"
        static let hotKey = "hotKey"
        static let searchHotKey = "searchHotKey"
        static let snapHotKey = "snapHotKey"
        static let snapLinksWindows = "snapLinksWindows"
        static let windowArrangements = "windowArrangements"
        static let launcherPicks = "launcherPicks"
        static let menuBarIcon = "menuBarIcon"
        static let pinnedPanelFrame = "pinnedPanelFrame"
        static let savedGroupNames = "savedGroupNames"
        static let pinnedGroups = "pinnedGroups"
        static let panelBlocks = "panelBlocks"
        static let panelBlock = "panelBlock"
        static let notchOpensOnHover = "notchOpensOnHover"
        static let accessMode = "accessMode"
        static let menuBarStat = "menuBarStat"
        static let menuBarHidesIcons = "menuBarHidesIcons"
        static let menuBarShortcuts = "menuBarShortcuts"
        static let offeredNowBlock = "offeredNowBlock"
        static let notchGlass = "notchGlass"
        static let notchGlassFollowsSystem = "notchGlassFollowsSystem"
        static let notchGlassTint = "notchGlassTint"
        static let notchAgentMoments = "notchAgentMoments"
        static let notchAgentStartMoments = "notchAgentStartMoments"
        static let notchShowsAgents = "notchShowsAgents"
        static let shotputTab = "shotputTab"
        static let agentMark = "agentMark"
        static let islandPlacement = "islandPlacement"
        static let notchServerMoments = "notchServerMoments"
        static let notchStorageMoments = "notchStorageMoments"
        static let lastSeenWhatsNewVersion = "lastSeenWhatsNewVersion"
        static let installTargets = "installTargets"
        static let nowShowsDevServers = "nowShowsDevServers"
        static let nowSections = "nowSections"
        static let nowShortcuts = "nowShortcuts"
        static let nowShortcutsIntroduced = "nowShortcutsIntroduced"
        static let nowPlayingIntroduced = "nowPlayingIntroduced"
        static let nowShowsAppPorts = "nowShowsAppPorts"
        static let nowShowsSystemPorts = "nowShowsSystemPorts"
        static let hiddenPortOwners = "hiddenPortOwners"
        static let showsUsageLimits = "showsUsageLimits"
        static let dismissedUsageLimitsOffer = "dismissedUsageLimitsOffer"
        static let notchLimitMoments = "notchLimitMoments"
    }
}

private extension UserDefaults {
    func flag(_ key: String, default fallback: Bool) -> Bool {
        object(forKey: key) == nil ? fallback : bool(forKey: key)
    }
}
