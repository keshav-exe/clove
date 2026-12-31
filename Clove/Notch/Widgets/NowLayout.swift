import SwiftUI

/// A section of the Now board. You choose which show, and in what order.
enum NowSection: String, CaseIterable, Identifiable, Sendable {
    case agents
    case vitals
    case busy
    case playing
    case ports
    case limits
    case elsewhere
    case shortcuts

    var id: String { rawValue }

    /// MCP servers and containers are opt-in: they would crowd out the quick actions.
    static let defaults = allCases.filter { $0 != .elsewhere }

    var title: String {
        switch self {
        case .agents: "Agents at work"
        case .ports: "Servers and ports"
        case .limits: "Plan limits"
        case .busy: "Top CPU users"
        case .elsewhere: "MCP servers and containers"
        case .vitals: "Activity"
        case .playing: "Now Playing"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .agents: "sparkles"
        case .ports: "network"
        case .limits: "gauge.with.dots.needle.67percent"
        case .busy: "flame"
        case .elsewhere: "server.rack"
        case .vitals: "waveform.path.ecg"
        case .playing: "play.circle"
        case .shortcuts: "square.grid.2x2"
        }
    }
}

// Older layouts can contain repeated IDs. Keep the first occurrence in
// both the board and the settings editor, and persist that order on edit.
private extension Array where Element: Hashable {
    var uniqueInOrder: Self {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

extension SettingsStore {
    var boardSections: [NowSection] {
        get { nowSections.uniqueInOrder }
        set { nowSections = newValue.uniqueInOrder }
    }

    var boardShortcuts: [CareShortcut] {
        get { nowShortcuts.uniqueInOrder }
        set { nowShortcuts = newValue.uniqueInOrder }
    }

    /// Moves a section one place up (-1) or down (+1).
    func moveSection(_ section: NowSection, by offset: Int) {
        guard let index = boardSections.firstIndex(of: section) else { return }
        let target = index + offset
        guard boardSections.indices.contains(target) else { return }
        boardSections.swapAt(index, target)
    }

    func setSection(_ section: NowSection, shown: Bool) {
        if shown {
            guard !boardSections.contains(section) else { return }
            // Comes back where it sits in the catalogue, among those shown.
            let order = NowSection.allCases
            let position = boardSections.firstIndex { order.firstIndex(of: $0)! > order.firstIndex(of: section)! } ?? boardSections.endIndex
            boardSections.insert(section, at: position)
        } else {
            boardSections.removeAll { $0 == section }
        }
    }

    func setShortcut(_ shortcut: CareShortcut, shown: Bool) {
        if shown {
            guard !boardShortcuts.contains(shortcut) else { return }
            boardShortcuts.append(shortcut)
        } else {
            boardShortcuts.removeAll { $0 == shortcut }
        }
    }

    func shortcutBinding(_ shortcut: CareShortcut) -> Binding<Bool> {
        Binding { self.boardShortcuts.contains(shortcut) } set: { self.setShortcut(shortcut, shown: $0) }
    }

    func sectionBinding(_ section: NowSection) -> Binding<Bool> {
        Binding { self.boardSections.contains(section) } set: { self.setSection(section, shown: $0) }
    }
}
