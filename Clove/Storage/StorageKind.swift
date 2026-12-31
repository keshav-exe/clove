import SwiftUI

/// What the disk holds, in the order the parts sit on the bar. What can be
/// cleared goes last, so clearing it only frees the end of the bar and the
/// rest stays where you were looking.
enum StorageKind: Int, CaseIterable, Identifiable, Sendable, Codable {
    case apps
    case developer
    case photos
    case movies
    case documents
    case music
    case system
    case caches
    case trash

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .apps: "Apps"
        case .developer: "Developer"
        case .photos: "Photos"
        case .movies: "Movies"
        case .documents: "Documents"
        case .music: "Music"
        case .system: "System data"
        case .caches: "Caches"
        case .trash: "Trash"
        }
    }

    /// SF Symbols, drawn hierarchical so they read as two-tone like the rest of macOS.
    var symbol: String {
        switch self {
        case .apps: "macwindow.and.cursorarrow"
        case .developer: "shippingbox.fill"
        case .photos: "photo.fill"
        case .movies: "film.fill"
        case .documents: "doc.text.fill"
        case .music: "music.note"
        case .system: "gearshape.fill"
        case .caches: "square.stack.3d.up.fill"
        case .trash: "trash.fill"
        }
    }

    /// Its colour on the bar, in the legend and beside its files.
    var tint: Color {
        switch self {
        case .apps: Palette.Vivid.blue
        case .developer: Palette.Vivid.green
        case .photos: Palette.Vivid.pink
        case .movies: Palette.Vivid.violet
        case .documents: Palette.Vivid.cyan
        case .music: Palette.Vivid.yellow
        case .system: Palette.inkSecondary
        case .caches: Palette.Vivid.orange
        case .trash: Palette.Vivid.red
        }
    }

    /// Whether a row in this kind can go to the Trash from Clove. System data
    /// has no rows, and the Trash is emptied as a whole.
    var allowsMoveToTrash: Bool {
        switch self {
        case .system, .trash: false
        default: true
        }
    }

    /// Where this kind lives. System data is whatever's left once these are counted.
    var roots: [StorageRoot] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        func folder(_ path: String) -> StorageRoot {
            StorageRoot(url: home.appending(path: path, directoryHint: .isDirectory), listsChildren: true)
        }
        func whole(_ path: String) -> StorageRoot {
            StorageRoot(url: home.appending(path: path, directoryHint: .isDirectory), listsChildren: false)
        }
        switch self {
        case .apps:
            return [StorageRoot(url: URL(filePath: "/Applications", directoryHint: .isDirectory), listsChildren: true), folder("Applications")]
        case .developer:
            // Code folders list their projects; toolchains and agent folders count
            // as one thing each. ~/.cache stays here rather than in Caches: it's
            // mostly downloaded models, which apps don't rebuild on their own.
            return ["Library/Developer", "Developer", "Code", "Projects", "src", "GitHub"].map(folder)
                + [
                    ".npm", ".cargo", ".rustup", ".gradle", ".m2", ".pub-cache", "go", ".bun",
                    ".cache", ".ollama", ".docker", "Library/pnpm", "Library/Containers/com.docker.docker",
                    ".claude", ".cursor", ".codex", ".gemini", ".agents",
                ].map(whole)
        case .photos:
            return [folder("Pictures")]
        case .movies:
            return [folder("Movies")]
        case .documents:
            return [folder("Documents"), folder("Desktop"), folder("Downloads")]
        case .music:
            return [folder("Music")]
        case .system:
            return []
        case .caches:
            return [folder("Library/Caches")]
        case .trash:
            return [folder(".Trash")]
        }
    }
}

/// A folder a kind is measured from. Rows in the list are either the folder's
/// children (each project in ~/Developer) or the folder itself (~/.npm).
struct StorageRoot: Sendable, Hashable {
    let url: URL
    let listsChildren: Bool
}

enum StorageFormat {
    /// Decimal gigabytes, like Finder, with one decimal. Under 0.1 GB it's whole megabytes.
    static func gb(_ bytes: Int64) -> String {
        gb(Double(bytes) / 1e9)
    }

    static func gb(_ gigabytes: Double) -> String {
        let value = max(0, gigabytes)
        if value >= 1000 {
            return String(format: "%.1f TB", value / 1000)
        }
        if value < 0.1 {
            return String(format: "%.0f MB", value * 1000)
        }
        return String(format: "%.1f GB", value)
    }

    /// The disk's size reads as a round number: 494 GB, not 494.4 GB.
    static func capacity(_ bytes: Int64) -> String {
        let value = Double(bytes) / 1e9
        if value >= 1000 {
            return String(format: "%.0f TB", (value / 1000).rounded())
        }
        return String(format: "%.0f GB", value.rounded())
    }

    static func path(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path(percentEncoded: false)
        let path = url.path(percentEncoded: false)
        let trimmed = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
        if trimmed.hasPrefix(home) {
            return "~/" + trimmed.dropFirst(home.hasSuffix("/") ? home.count : home.count + 1)
        }
        return trimmed
    }
}
