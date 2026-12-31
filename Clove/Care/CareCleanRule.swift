import Foundation

/// The parts of a clean, in the order they're scanned.
enum CareCleanSection: String, CaseIterable, Identifiable, Sendable {
    case userEssentials
    case appCaches
    case browsers
    case cloudOffice
    case developer
    case apps
    case virtualization
    case applicationSupport
    case leftovers
    case system
    case projects
    case installers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .userEssentials: "User essentials"
        case .appCaches: "macOS app caches"
        case .browsers: "Browsers"
        case .cloudOffice: "Cloud & Office"
        case .developer: "Developer tools"
        case .apps: "Apps & utilities"
        case .virtualization: "Virtualization"
        case .applicationSupport: "Application Support"
        case .leftovers: "App leftovers"
        case .system: "System"
        case .projects: "Project build artifacts"
        case .installers: "Installers"
        }
    }

    var symbol: String {
        switch self {
        case .userEssentials: "person.crop.circle"
        case .appCaches: "macwindow"
        case .browsers: "safari"
        case .cloudOffice: "icloud"
        case .developer: "hammer"
        case .apps: "square.grid.2x2"
        case .virtualization: "cube"
        case .applicationSupport: "folder"
        case .leftovers: "shippingbox"
        case .system: "cpu"
        case .projects: "folder.badge.gearshape"
        case .installers: "arrow.down.app"
        }
    }

    /// One line under the section title.
    var what: String {
        switch self {
        case .userEssentials: "Your app caches, logs and recent-items lists. Apps make them again."
        case .appCaches: "Caches macOS's own apps and services keep: QuickLook, Maps, Photos analysis and more."
        case .browsers: "Web and code caches browsers keep. Sign-ins, history and extensions stay."
        case .cloudOffice: "Caches from Dropbox, Google Drive, OneDrive and Office apps."
        case .developer: "Package, build and tool caches from npm, pip, Cargo, Xcode, Docker and others."
        case .apps: "Caches from the apps you use: chat, media, games, editors, utilities."
        case .virtualization: "Caches from VM tools. Your virtual machines aren't touched."
        case .applicationSupport: "Logs and caches apps keep under Application Support."
        case .leftovers: "Caches, logs and saved state from apps that are no longer installed."
        case .system: "Caches tied to this Mac's hardware."
        case .projects: "node_modules, target, build and other folders your tools rebuild."
        case .installers: "Disk images, packages and installer zips you've already used."
        }
    }
}

/// One cleanup rule: a label and the paths (globs, relative to
/// home) it clears.
struct CareCleanRule: Sendable, Hashable {
    let section: CareCleanSection
    let label: String
    let safety: TempSpot.Safety
    let paths: [String]

    init(_ section: CareCleanSection, _ label: String, _ safety: TempSpot.Safety, _ paths: [String]) {
        self.section = section
        self.label = label
        self.safety = safety
        self.paths = paths
    }

    /// Your logs, recent-item lists and Mail downloads.
    /// The cache sweep goes last: a path a named rule already claimed is skipped.
    static let essentials: [CareCleanRule] = [
        .init(.userEssentials, "User app logs", .rebuilt, ["Library/Logs/*"]),
        .init(.userEssentials, "Recent items list", .checkFirst, [
            "Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentApplications.sfl*",
            "Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentDocuments.sfl*",
            "Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentServers.sfl*",
            "Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.RecentHosts.sfl*",
        ]),
        .init(.userEssentials, "Mail downloads", .checkFirst, ["Library/Containers/com.apple.mail/Data/Library/Mail Downloads/*"]),
        .init(.leftovers, "Crash reporter data", .rebuilt, ["Library/Application Support/CrashReporter/*"]),
    ]

    static let cacheSweep = CareCleanRule(.userEssentials, "User app cache", .rebuilt, ["Library/Caches/*"])

    static var all: [CareCleanRule] { essentials + catalog + [cacheSweep] }
}
