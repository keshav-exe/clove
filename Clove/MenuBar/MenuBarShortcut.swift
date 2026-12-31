import SwiftUI

/// A Clove tool that can have its own icon in the menu bar.
enum MenuBarShortcut: String, CaseIterable, Identifiable, Sendable {
    case activity
    case storage
    case skills
    case trending
    case clean
    case apps
    case optimize
    case health
    case explorer

    enum Target: Equatable {
        case panel(PanelBlock)
        case section(SidebarItem)
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .activity: "Activity"
        case .storage: "Storage"
        case .skills: "Skills"
        case .trending: "Trending"
        case .clean: "Clean"
        case .apps: "Apps"
        case .optimize: "Optimize"
        case .health: "Health"
        case .explorer: "Explore Disk"
        }
    }

    var symbol: String {
        switch self {
        case .activity: "waveform.path.ecg"
        case .storage: "internaldrive"
        case .skills: "square.stack.3d.up"
        case .trending: "chart.line.uptrend.xyaxis"
        case .clean: "sparkles"
        case .apps: "app.badge"
        case .optimize: "gauge.with.dots.needle.67percent"
        case .health: "heart.text.square"
        case .explorer: "chart.pie"
        }
    }

    var tint: Color {
        switch self {
        case .activity: Palette.Vivid.violet
        case .storage: Palette.Vivid.orange
        case .skills, .apps: Palette.Vivid.blue
        case .trending: Palette.Vivid.pink
        case .clean, .explorer: Palette.Vivid.cyan
        case .optimize: Palette.Vivid.green
        case .health: Palette.Vivid.red
        }
    }

    private var block: PanelBlock? {
        switch self {
        case .activity: .now
        case .storage: .storage
        case .skills: .skills
        case .trending: .trending
        case .clean, .apps, .optimize, .health, .explorer: nil
        }
    }

    var section: SidebarItem {
        switch self {
        case .activity: .running
        case .storage: .storage
        case .skills: .library(.all)
        case .trending: .discover
        case .clean: .clean
        case .apps: .apps
        case .optimize: .optimize
        case .health: .health
        case .explorer: .explorer
        }
    }

    /// The panel when the tool has a tab there now, or its page in the window.
    func target(tabs: [PanelBlock]) -> Target {
        if let block, tabs.contains(block) { return .panel(block) }
        return .section(section)
    }

    func detail(tabs: [PanelBlock]) -> String {
        switch target(tabs: tabs) {
        case .panel: "Opens the panel"
        case .section: "Opens Clove's window"
        }
    }
}

extension SettingsStore {
    /// Chosen shortcuts in order, then the rest, so each has a row to drag.
    var menuBarShortcutOrder: Binding<[MenuBarShortcut]> {
        Binding {
            self.menuBarShortcuts + MenuBarShortcut.allCases.filter { !self.menuBarShortcuts.contains($0) }
        } set: { order in
            self.menuBarShortcuts = order.filter { self.menuBarShortcuts.contains($0) }
        }
    }

    func menuBarShortcutBinding(_ shortcut: MenuBarShortcut) -> Binding<Bool> {
        Binding {
            self.menuBarShortcuts.contains(shortcut)
        } set: { shown in
            self.menuBarShortcuts.removeAll { $0 == shortcut }
            if shown { self.menuBarShortcuts.append(shortcut) }
        }
    }
}
