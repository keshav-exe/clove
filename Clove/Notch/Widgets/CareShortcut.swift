import Foundation

/// A one-tap Mac care action for the notch. Some open a page in Clove; the
/// rest run right there and say how it went.
enum CareShortcut: String, CaseIterable, Identifiable, Sendable {
    case activity
    case clean
    case emptyTrash
    case clearCaches
    case flushDNS
    case refreshThumbnails
    case explore
    case apps
    case health
    case optimize
    case storage

    var id: String { rawValue }

    /// What a new notch shows: three destinations, with maintenance tasks opt-in.
    static let defaults: [CareShortcut] = [.clean, .apps, .health]

    /// Four fit on one line of the island; more wrap onto a second.
    static let suggestedLimit = 4

    var title: String {
        switch self {
        case .activity: "Activity"
        case .clean: "Clean"
        case .emptyTrash: "Empty Trash"
        case .clearCaches: "Clear Caches"
        case .flushDNS: "Flush DNS"
        case .refreshThumbnails: "Fix Thumbnails"
        case .explore: "Explore Disk"
        case .apps: "Apps"
        case .health: "Health"
        case .optimize: "Optimize"
        case .storage: "Storage"
        }
    }

    var symbol: String {
        switch self {
        case .activity: "waveform.path.ecg"
        case .clean: "sparkles"
        case .emptyTrash: "trash"
        case .clearCaches: "archivebox"
        case .flushDNS: "network"
        case .refreshThumbnails: "photo.on.rectangle"
        case .explore: "chart.pie"
        case .apps: "app.badge"
        case .health: "heart.text.square"
        case .optimize: "gauge.with.dots.needle.67percent"
        case .storage: "internaldrive"
        }
    }

    /// For settings: what a tap does.
    var detail: String {
        switch self {
        case .activity: "Opens Activity, even when the meters are hidden."
        case .clean: "Opens Clean and looks for caches, logs and old builds."
        case .emptyTrash: "Empties the Trash. Tap twice: once to see how much, once to do it."
        case .clearCaches: "Moves app caches to the Trash, the same as Storage does. Tap twice."
        case .flushDNS: "Flushes the DNS cache when a site won't load. Asks for your password."
        case .refreshThumbnails: "Rebuilds QuickLook thumbnails and icons when they look wrong."
        case .explore: "Opens Explore Disk."
        case .apps: "Opens Apps, to uninstall or slim one."
        case .health: "Opens Health, with the live readings."
        case .optimize: "Opens Optimize."
        case .storage: "Opens Storage."
        }
    }

    /// Where it goes, for the ones that open a page.
    var destination: SidebarItem? {
        switch self {
        case .activity: .running
        case .clean: .clean
        case .explore: .explorer
        case .apps: .apps
        case .health: .health
        case .optimize: .optimize
        case .storage: .storage
        case .emptyTrash, .clearCaches, .flushDNS, .refreshThumbnails: nil
        }
    }

    /// The maintenance task it runs in place, if it's one of those.
    var task: CareOptimizeTask? {
        switch self {
        case .flushDNS: .networkOptimization
        case .refreshThumbnails: .cacheRefresh
        default: nil
        }
    }

    /// Clears something: the first tap only arms it.
    var needsConfirm: Bool { self == .emptyTrash || self == .clearCaches }
}
