import Darwin
import Foundation

/// Paths no clean ever touches, whatever a rule's glob reaches.
enum CareProtection {
    /// Folders tools depend on, relative to home. Globs.
    static let homePatterns: [String] = [
        "Library/Caches/ms-playwright",
        "Library/Caches/ms-playwright*",
        "Library/Caches/camoufox*",
        "Library/Caches/Cypress*",
        ".gradle/caches/*",
        ".gradle/daemon/*",
        ".ollama/models/*",
        "Library/Caches/com.nssurge.surge-mac/*",
        "Library/Application Support/com.nssurge.surge-mac/*",
        "Library/Caches/org.R-project.R/R/renv/*",
        "Library/Caches/JetBrains*",
        "Library/Caches/com.jetbrains.toolbox*",
        "Library/Caches/tealdeer/tldr-pages",
        "Library/Application Support/JetBrains*",
        "Library/Caches/com.apple.finder",
        "Library/Mobile Documents*",
        "Library/Caches/com.apple.FontRegistry*",
        "Library/Caches/com.apple.spotlight*",
        "Library/Caches/com.apple.Spotlight*",
        "Library/Caches/CloudKit*",
        "Library/Caches/kitty",
        "Library/Caches/pypoetry/virtualenvs*",
        "Library/Caches/pnpm/dlx*",
        "Library/Caches/llama.cpp",
        "Library/Caches/Buzz",
        // Local database and session state, installed dependencies, recovery copies.
        ".prometheus/data", ".prometheus/data/*",
        ".jupyter/runtime", ".jupyter/runtime/*",
        ".yarn/berry/cache", ".yarn/berry/cache/*",
        ".gitconfig.lock", ".gitconfig.bak*",
        ".config/fish/fish_history.bak*",
        ".bash_history.bak*", ".zsh_history.bak*",
    ]

    /// Shared roots many tools write into :
    /// the folder itself is never removed, what's inside still can be.
    static let exactRoots: Set<String> = [
        ".cache", ".config", ".local", ".local/bin", ".local/lib", ".local/share", ".local/state",
        "Library/Unity", "Library/Application Support/Epic",
    ]

    /// Chromium extension storage: settings, state, rules and MV3 service
    /// worker scripts. Clearing them breaks extensions.
    static let anywhereSegments: [String] = [
        "/Local Extension Settings", "/Sync Extension Settings", "/Managed Extension Settings",
        "/Extension State", "/Extension Rules", "/Extension Scripts",
        "/Service Worker/ScriptCache", "/Service Worker/Database",
    ]

    /// Clove's own data, which a sweep of ~/Library/Caches would otherwise reach.
    static var ownBundleID: String { Bundle.main.bundleIdentifier ?? "com.clove" }

    static func isProtected(_ url: URL, home: URL = .homeDirectory) -> Bool {
        let path = StorageSafety.trimmedPath(url)
        let homePath = StorageSafety.trimmedPath(home)
        for segment in anywhereSegments where path.hasSuffix(segment) || path.contains(segment + "/") {
            return true
        }
        guard path.hasPrefix(homePath + "/") else { return false }
        let relative = String(path.dropFirst(homePath.count + 1))
        if relative.contains(ownBundleID) { return true }
        if exactRoots.contains(where: { $0.caseInsensitiveCompare(relative) == .orderedSame }) { return true }
        for pattern in homePatterns where matches(pattern, relative) || matches(pattern + "/*", relative) {
            return true
        }
        return false
    }

    /// Bash `case` matching: `*` crosses `/`, so a trailing `/*` covers the
    /// whole subtree.
    static func matches(_ pattern: String, _ path: String) -> Bool {
        fnmatch(pattern, path, 0) == 0
    }
}
