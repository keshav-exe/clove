import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case now
    case menuBar
    case windows
    case sources
    case shortcuts
    case privacy
    case about

    var id: String { rawValue }

    static var visibleCases: [SettingsPane] { allCases }

    var title: String {
        switch self {
        case .general: "General"
        case .now: "Now"
        case .menuBar: "Menu Bar"
        case .windows: "Windows"
        case .sources: "Folders"
        case .shortcuts: "Shortcuts"
        case .privacy: "Privacy"
        case .about: "About"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .now: "dot.radiowaves.left.and.right"
        case .menuBar: "menubar.rectangle"
        case .windows: "rectangle.split.2x1"
        case .sources: "folder"
        case .shortcuts: "keyboard"
        case .privacy: "lock.shield"
        case .about: "info.circle"
        }
    }
}
