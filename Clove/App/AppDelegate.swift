import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    lazy var updates = UpdateService()

    private var notch: NotchController?
    private var live: NotchLiveMonitor?
    private let hotKeys = HotKeyCenter()
    private let menu = CloveMenu()
    private var statusItem: StatusItemController?
    private lazy var launcher = LauncherController(model: model)
    /// Menu bar mode only.
    private var panel: PanelController?
    private var island: NotchModel?
    private let dock = DockPresence()
    private let snapper = WindowSnapper()
    private lazy var menuBarExtras = MenuBarExtras(settings: model.settings)

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppIcon.shared.start()
        let island = NotchModel(agents: AgentActivityStore(), settings: model.settings)
        self.island = island
        let notch = NotchController(model: model, notch: island, menu: menu)
        configureMenu(menu)
        self.notch = notch

        let live = NotchLiveMonitor(model: model, notch: island)
        live.openStorage = { [weak self] in self?.openPanel(on: .storage) }
        self.live = live

        WindowBridge.shared.toggleQuickPanel = { [weak self] in
            self?.togglePanel()
        }

        hotKeys.handler = { [weak self] key in
            switch key {
            case .panel: self?.togglePanel()
            case .search: self?.toggleLauncher()
            case .snap: self?.snapper.press()
            case .snapUp: self?.snapper.choose { $0.press(.up) }
            case .snapDown: self?.snapper.choose { $0.press(.down) }
            case .snapLeft: self?.snapper.choose { $0.press(.left) }
            case .snapRight: self?.snapper.choose { $0.press(.right) }
            case .snapLastLayout: self?.snapper.choose { $0.stepArrangement(by: -1) }
            case .snapNextLayout: self?.snapper.choose { $0.stepArrangement(by: 1) }
            case .snapSmaller: self?.snapper.choose { $0.resize(by: -1) }
            case .snapBigger: self?.snapper.choose { $0.resize(by: 1) }
            case .snapDisplay: self?.snapper.choose { $0.nextScreen() }
            case .snapCancel: self?.snapper.cancel()
            case .snapPutBack: self?.snapper.putBack()
            }
        }
        snapper.modifiers = { [weak self] in self?.model.settings.snapHotKey?.modifiers ?? [] }
        snapper.onHolding = { [weak self] in self?.takeSnappingKeys($0) }
        snapper.links.isOn = { [weak self] in self?.model.settings.snapLinksWindows ?? false }
        WindowBridge.shared.saveArrangement = { [weak self] in self?.saveArrangement() }
        WindowBridge.shared.restoreArrangement = { [weak self] in self?.snapper.restore($0) }
        configureLauncher()
        WindowBridge.shared.suspendHotKey = { [weak self] suspended in
            guard let self else { return }
            if suspended {
                HotKeyCenter.Key.allCases.forEach(hotKeys.unregister)
            } else {
                applyHotKey()
            }
        }

        // Upgrading from the menu bar era: take the notch, unless another
        // notch app already has it. What's New shows the choice either way.
        if model.settings.hasCompletedOnboarding, !model.settings.hasChosenAccessMode {
            model.settings.accessMode = NotchNeighbors.suggestedMode
        }

        applySettings()
        watchSettings()
        menuBarExtras.onOpen = { [weak self] in self?.openShortcut($0, from: $1) }
        menuBarExtras.start()
        InsertTarget.startObserving()
        updates.start()

        dock.start()
        if !model.settings.hasCompletedOnboarding || !LaunchAtLogin.startedThisLaunch {
            LibraryWindowTracker.shared.showLibraryWindow()
        }

        #if DEBUG
        // `-panelPreview <block>`: open the panel pinned on a block, for screenshots.
        if let index = CommandLine.arguments.firstIndex(of: "-panelPreview") {
            let name = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : ""
            let block = PanelBlock(rawValue: name)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.notch?.setPinned(true)
                self?.panel?.setPinned(true)
                self?.openPanel(on: block)
            }
        }
        // `-permissionGuide <accessibility|fullDisk>`: show the guide, for screenshots.
        if let index = CommandLine.arguments.firstIndex(of: "-permissionGuide"), CommandLine.arguments.indices.contains(index + 1),
           let permission = MacPermission(rawValue: CommandLine.arguments[index + 1]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { PermissionGuide.shared.show(permission) }
        }
        // `-notchMotion`: open and close the notch a few times, for recording how it moves.
        if CommandLine.arguments.contains("-notchMotion") {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                for _ in 0..<3 {
                    self?.notch?.open(nil, focused: CommandLine.arguments.contains("-focused"))
                    try? await Task.sleep(for: .milliseconds(740))
                    self?.notch?.close()
                    try? await Task.sleep(for: .milliseconds(900))
                }
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        LibraryWindowTracker.shared.showLibraryWindow()
        return true
    }

    // MARK: - Settings

    private func applySettings() {
        let settings = model.settings
        dock.isPermanent = !settings.hideDockIcon || !settings.hasCompletedOnboarding
        applyHotKey()
        applyMode()
        if settings.hasCompletedOnboarding {
            live?.start()
        } else {
            live?.stop()
        }
        if !settings.showsUsageLimits {
            model.limits.reset()
        }
    }

    // MARK: - Mode

    /// Shows Clove where you chose: the notch, or an icon and panel in the
    /// menu bar. Switching takes effect at once; the other one is torn down.
    private func applyMode() {
        let settings = model.settings
        let onboarded = settings.hasCompletedOnboarding
        switch settings.accessMode {
        case .notch:
            panel?.tearDown()
            panel = nil
            notch?.setPinned(settings.keepPanelOnTop)
            notch?.setVisible(onboarded)
        case .menuBar:
            notch?.setVisible(false)
            guard onboarded else { break }
            if panel == nil, let island {
                panel = PanelController(model: model, notch: island)
            }
            panel?.setPinned(settings.keepPanelOnTop)
        }
        if onboarded, settings.showsMenuBarIcon {
            if statusItem == nil { statusItem = StatusItemController(menu: menu) }
        } else {
            statusItem?.remove()
            statusItem = nil
        }
        applyMenuBarStat()
    }

    private var statTask: Task<Void, Never>?

    /// Refreshes the number beside the icon on the stat's own schedule. Nothing
    /// runs when the icon is shown alone.
    private func applyMenuBarStat() {
        statTask?.cancel()
        let stat = model.settings.menuBarStat
        guard stat != .none, let item = statusItem else {
            statusItem?.setStat(nil)
            return
        }
        statTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let reading = await stat.reading(known: self.model.knownServers)
                guard !Task.isCancelled else { return }
                item.setStat(reading)
                try? await Task.sleep(for: stat.interval)
            }
        }
    }

    private func openPanel(on block: PanelBlock?) {
        switch model.settings.accessMode {
        case .notch:
            notch?.open(block)
        case .menuBar:
            if let block, model.settings.stripTabs.contains(block) { model.settings.panelBlock = block }
            panel?.show(relativeTo: statusItem?.button)
        }
    }

    /// A tool's own menu bar icon: its panel tab, dropped from that icon in
    /// menu bar mode, or its page in the window.
    private func openShortcut(_ shortcut: MenuBarShortcut, from button: NSStatusBarButton) {
        let settings = model.settings
        switch shortcut.target(tabs: settings.stripTabs) {
        case .section(let destination):
            menu.onShow(destination)
        case .panel(let block) where settings.accessMode == .notch:
            notch?.open(block)
        case .panel(let block):
            let isSameTab = settings.currentTab == block
            settings.panelBlock = block
            if isSameTab {
                panel?.toggle(relativeTo: button)
            } else {
                panel?.show(relativeTo: button)
            }
        }
    }

    /// The menu on the menu bar icon, and on a right click on the notch.
    private func configureMenu(_ menu: CloveMenu) {
        menu.onSearch = { [weak self] in self?.toggleLauncher() }
        menu.searchShortcut = { [weak self] in self?.model.settings.searchHotKey }
        menu.shortcuts = { [weak self] in self?.model.settings.menuBarShortcuts ?? [] }
        menu.iconsAreHidden = { [weak self] in self?.menuBarExtras.iconsAreHidden }
        menu.onToggleIcons = { [weak self] in self?.menuBarExtras.toggleIcons() }
        menu.onOpenPanel = { [weak self] in
            self?.togglePanel()
        }
        menu.onShow = { [weak self] destination in
            self?.notch?.close()
            self?.panel?.hide()
            NSApp.activate()
            WindowBridge.shared.showLibraryWindow()
            self?.model.show(destination)
        }
        menu.onSettings = { [weak self] in
            self?.notch?.close()
            self?.panel?.hide()
            WindowBridge.shared.showSettings()
        }
        menu.onCheckForUpdates = { [weak self] in
            self?.updates.checkNow()
        }
        menu.panelShortcut = { [weak self] in
            guard let settings = self?.model.settings, settings.hotKeyEnabled else { return nil }
            return settings.hotKey
        }
        menu.badge = { [weak self] destination in
            guard let model = self?.model else { return nil }
            switch destination {
            case .cleanup:
                let count = model.cleanupCandidates.count
                return count == 0 ? nil : count.formatted(.number)
            case .storage:
                return model.storage.recommendation.map { StorageFormat.gb(model.storage.clearableBytes(for: $0)) }
            default:
                return nil
            }
        }
        menu.onQuit = {
            NSApp.terminate(nil)
        }
    }

    private func configureLauncher() {
        launcher.onOpenPage = { [weak self] in self?.menu.onShow($0) }
        launcher.onCommand = { [weak self] command in
            guard let self else { return }
            switch command {
            case .openPanel: togglePanel()
            case .toggleIcons: menuBarExtras.toggleIcons()
            case .snapNext: snapper.snapNext()
            case .arrangeWindows: snapper.arrangeAll()
            case .stackWindows: snapper.arrange(.stack)
            case .columnWindows: snapper.arrange(.columns)
            case .gridWindows: snapper.arrange(.grid)
            case .fillScreen: snapper.put(.fill)
            case .centreWindow: snapper.put(.centre)
            case .leftHalf: snapper.put(.left)
            case .rightHalf: snapper.put(.right)
            case .nextDisplay: snapper.sendToNextScreen()
            case .saveWindows: saveArrangement()
            case .putWindowsBack: snapper.putBack()
            case .newSkill:
                menu.onShow(.library(.all))
                model.isShowingSkillBuilder = true
            case .settings: menu.onSettings()
            case .checkForUpdates: menu.onCheckForUpdates()
            case .quit: menu.onQuit()
            }
        }
        launcher.onArrangement = { [weak self] in self?.snapper.restore($0) }
        launcher.iconsAreHidden = { [weak self] in self?.menuBarExtras.iconsAreHidden }
    }

    /// Saves what's on screen, then opens Settings on it, ready for a name.
    private func saveArrangement() {
        Task {
            guard let arrangement = await snapper.capture() else { return }
            model.settings.windowArrangements.append(arrangement)
            SettingsOpener.open(.windows)
        }
    }

    private func toggleLauncher() {
        guard model.settings.hasCompletedOnboarding else { return }
        if !launcher.isShown {
            notch?.close()
            // A pinned panel is meant to stay put.
            if !model.settings.keepPanelOnTop { panel?.hide() }
        }
        launcher.toggle()
    }

    private func takeSnappingKeys(_ holding: Bool) {
        guard let modifiers = model.settings.snapHotKey?.modifiers else { return }
        for (key, code) in HotKeyCenter.Key.whileSnapping {
            if holding {
                hotKeys.register(KeyChord(keyCode: code, modifiers: modifiers), for: key)
            } else {
                hotKeys.unregister(key)
            }
        }
    }

    private func applyHotKey() {
        let settings = model.settings
        // Let go of them all first, so two shortcuts can trade keys.
        HotKeyCenter.Key.permanent.forEach(hotKeys.unregister)
        let panelChord = settings.hotKeyEnabled ? settings.hotKey : nil
        settings.hotKeyIsRegistered = panelChord.map { hotKeys.register($0, for: .panel) } ?? true
        settings.searchHotKeyIsRegistered = settings.searchHotKey.map { hotKeys.register($0, for: .search) } ?? true
        let ready = settings.hasCompletedOnboarding
        settings.snapHotKeyIsRegistered = ready ? settings.snapHotKey.map { hotKeys.register($0, for: .snap) } ?? true : true
    }

    private func watchSettings() {
        withObservationTracking {
            let settings = model.settings
            _ = settings.hotKey
            _ = settings.hotKeyEnabled
            _ = settings.searchHotKey
            _ = settings.snapHotKey
            _ = settings.menuBarIcon
            _ = settings.hideDockIcon
            _ = settings.keepPanelOnTop
            _ = settings.hasCompletedOnboarding
            _ = settings.accessMode
            _ = settings.menuBarStat
            _ = settings.islandPlacement
            _ = settings.showsUsageLimits
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.applySettings()
                self?.watchSettings()
            }
        }
    }

    private func togglePanel() {
        switch model.settings.accessMode {
        case .notch: notch?.toggle()
        case .menuBar: panel?.toggle(relativeTo: statusItem?.button)
        }
    }
}
