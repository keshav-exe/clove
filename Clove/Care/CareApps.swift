import AppKit
import Foundation

/// An installed app and what it would leave behind.
struct CareApp: Identifiable, Sendable, Hashable {
    let url: URL
    let name: String
    let bundleID: String
    var bytes: Int64
    let lastUsed: Date?
    let isAppStore: Bool

    var id: URL { url }
}

/// A file an app keeps outside its bundle.
struct CareLeftover: Identifiable, Sendable, Hashable {
    let url: URL
    let bytes: Int64
    /// Under /Library: removing it needs an administrator.
    let needsAdmin: Bool

    var id: URL { url }
}

enum CareApps {
    static let roots = [URL(filePath: "/Applications"), URL.homeDirectory.appending(path: "Applications")]

    // MARK: - Listing

    /// Apps in /Applications and ~/Applications, one folder deep, not Apple's.
    static func installed() -> [CareApp] {
        var apps: [CareApp] = []
        var seen: Set<String> = []
        for root in roots {
            for child in TempDataScanner.children(of: root) {
                let bundles = child.pathExtension == "app" ? [child] : TempDataScanner.children(of: child).filter { $0.pathExtension == "app" }
                for url in bundles {
                    guard let app = describe(url), !seen.contains(app.bundleID) else { continue }
                    seen.insert(app.bundleID)
                    apps.append(app)
                }
            }
        }
        return apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func describe(_ url: URL) -> CareApp? {
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier, !bundleID.hasPrefix("com.apple.") else { return nil }
        // Apps macOS installed in /Applications (Safari, on a sealed volume) aren't ours to remove.
        if url.path(percentEncoded: false).hasPrefix("/System/") { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let lastUsed = MDItemCreateWithURL(nil, url as CFURL).flatMap { item in
            MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }
        let isAppStore = FileManager.default.fileExists(atPath: url.appending(path: "Contents/_MASReceipt").path(percentEncoded: false))
        return CareApp(url: url, name: name, bundleID: bundleID, bytes: 0, lastUsed: lastUsed, isAppStore: isAppStore)
    }

    static func isInstalled(bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    // MARK: - Leftovers

    /// Every file `find_app_files` and `find_app_system_files` would offer,
    /// that exists.
    static func leftovers(of app: CareApp, home: URL = .homeDirectory) -> [CareLeftover] {
        var found: [CareLeftover] = []
        var seen: Set<String> = [StorageSafety.trimmedPath(app.url)]
        func add(_ path: String, admin: Bool) {
            for match in CareCleanScanner.expand(path) {
                let trimmed = StorageSafety.trimmedPath(URL(filePath: match))
                guard !seen.contains(trimmed), !isBroadRoot(trimmed, home: StorageSafety.trimmedPath(home)) else { continue }
                seen.insert(trimmed)
                let url = URL(filePath: trimmed)
                if CareProtection.isProtected(url, home: home) { continue }
                found.append(CareLeftover(url: url, bytes: 0, needsAdmin: admin))
            }
        }
        let h = StorageSafety.trimmedPath(home)
        for path in userPatterns(for: app, home: h) { add(path, admin: false) }
        for path in systemPatterns(for: app) { add(path, admin: true) }
        let sizes = DiskUsage.allocated(found.map(\.url))
        return zip(found, sizes).map { CareLeftover(url: $0.url, bytes: $1, needsAdmin: $0.needsAdmin) }.sorted { $0.bytes > $1.bytes }
    }

    static func userPatterns(for app: CareApp, home h: String) -> [String] {
        var paths: [String] = []
        let names = nameVariants(app.name)
        let id = app.bundleID
        let validID = isReverseDNS(id)

        for name in names where name.count >= 2 && !isCommonName(name) {
            let lower = name.lowercased()
            paths += [
                "\(h)/Library/Application Support/\(name)",
                "\(h)/Library/Caches/\(name)",
                "\(h)/Library/Logs/\(name)",
                "\(h)/Library/Preferences/\(name)",
                "\(h)/Library/Preferences/\(name).plist",
                "\(h)/Library/Saved Application State/\(name).savedState",
                "\(h)/Library/Services/\(name).workflow",
                "\(h)/Library/QuickLook/\(name).qlgenerator",
                "\(h)/Library/Internet Plug-Ins/\(name).plugin",
                "\(h)/Library/Audio/Plug-Ins/Components/\(name).component",
                "\(h)/Library/Audio/Plug-Ins/VST/\(name).vst",
                "\(h)/Library/Audio/Plug-Ins/VST3/\(name).vst3",
                "\(h)/Library/Audio/Plug-Ins/Digidesign/\(name).dpm",
                "\(h)/Library/PreferencePanes/\(name).prefPane",
                "\(h)/Library/Input Methods/\(name).app",
                "\(h)/Library/Screen Savers/\(name).saver",
                "\(h)/Library/Frameworks/\(name).framework",
                "\(h)/Library/Contextual Menu Items/\(name).plugin",
                "\(h)/Library/Spotlight/\(name).mdimporter",
                "\(h)/Library/ColorPickers/\(name).colorPicker",
                "\(h)/Library/Workflows/\(name).workflow",
                "\(h)/Library/Address Book Plug-Ins/\(name).bundle",
                "\(h)/Library/Accessibility/\(name).bundle",
                "\(h)/Library/Mail/Bundles/\(name).mailbundle",
                "\(h)/.config/\(name)", "\(h)/.config/\(lower)",
                "\(h)/.cache/\(name)", "\(h)/.cache/\(lower)",
                "\(h)/.local/share/\(name)", "\(h)/.local/share/\(lower)",
            ]
            if name.count >= 3 {
                paths += ["\(h)/Library/Caches/SentryCrash/\(name)", "\(h)/Library/Caches/KSCrash/\(name)"]
            }
        }

        if validID {
            paths += [
                "\(h)/Library/Application Support/\(id)",
                "\(h)/Library/Caches/\(id)",
                "\(h)/Library/Logs/\(id)",
                "\(h)/Library/Saved Application State/\(id).savedState",
                "\(h)/Library/Containers/\(id)",
                "\(h)/Library/WebKit/\(id)",
                "\(h)/Library/WebKit/com.apple.WebKit.WebContent/\(id)",
                "\(h)/Library/HTTPStorages/\(id)",
                "\(h)/Library/HTTPStorages/\(id).binarycookies",
                "\(h)/Library/Cookies/\(id).binarycookies",
                "\(h)/Library/Application Scripts/\(id)",
                "\(h)/Library/Input Methods/\(id).app",
                "\(h)/Library/Autosave Information/\(id)",
                "\(h)/Library/SyncedPreferences/\(id).plist",
                "\(h)/Library/Caches/com.plausiblelabs.crashreporter.data/\(id)",
                "\(h)/Library/Caches/\(id).ShipIt",
                "\(h)/Library/Caches/com.crashlytics.data/\(id)",
                "\(h)/Library/Application Support/com.bugsnag.Bugsnag/\(id)",
                "\(h)/Library/Preferences/\(id).plist",
                "\(h)/Library/Preferences/ByHost/\(id).*.plist",
                "\(h)/Library/LaunchAgents/\(id).plist",
                "\(h)/Library/LaunchAgents/\(id).*.plist",
                // Group containers are named TEAMID.<bundle id> or group.<bundle id>.
                "\(h)/Library/Group Containers/*.\(id)",
                "\(h)/Library/Group Containers/group.\(id)",
                "\(h)/Library/Containers/\(id).*",
                "\(h)/Library/Application Scripts/\(id).*",
            ]
            if let cache = darwinCacheRoot() { paths.append("\(cache)/\(id)") }
        }
        return paths
    }

    static func systemPatterns(for app: CareApp) -> [String] {
        let id = app.bundleID
        var paths: [String] = []
        for name in nameVariants(app.name) where name.count >= 2 && !isCommonName(name) {
            paths += [
                "/Library/Application Support/\(name)",
                "/Library/Preferences/\(name)",
                "/Library/Preferences/\(name).plist",
                "/Library/Frameworks/\(name).framework",
                "/Library/Internet Plug-Ins/\(name).plugin",
                "/Library/Input Methods/\(name).app",
                "/Library/Audio/Plug-Ins/Components/\(name).component",
                "/Library/Audio/Plug-Ins/VST/\(name).vst",
                "/Library/Audio/Plug-Ins/VST3/\(name).vst3",
                "/Library/Audio/Plug-Ins/Digidesign/\(name).dpm",
                "/Library/QuickLook/\(name).qlgenerator",
                "/Library/PreferencePanes/\(name).prefPane",
                "/Library/Screen Savers/\(name).saver",
                "/Library/Caches/\(name)",
                "/Library/Extensions/\(name).kext",
                "/Library/StartupItems/\(name)",
                "/Library/Logs/\(name)",
            ]
        }
        if isReverseDNS(id) {
            paths += [
                "/Library/Application Support/\(id)",
                "/Library/LaunchAgents/\(id).plist",
                "/Library/LaunchAgents/\(id).*.plist",
                "/Library/LaunchDaemons/\(id).plist",
                "/Library/LaunchDaemons/\(id).*.plist",
                "/Library/PrivilegedHelperTools/\(id)*",
                "/Library/Preferences/\(id).plist",
                "/Library/Receipts/\(id).bom",
                "/Library/Receipts/\(id).plist",
                "/Library/Input Methods/\(id).app",
                "/Library/Caches/\(id)",
                "/Library/Logs/\(id)",
            ]
        }
        return paths
    }

    // MARK: - Names

    /// The app's name, its base name without a channel suffix ("Zed Nightly"
    /// → "Zed") or trailing number, and its no-space, underscore and hyphen
    /// spellings.
    static func nameVariants(_ name: String) -> [String] {
        var names = [name]
        let suffixes = ["Nightly", "Beta", "Alpha", "Dev", "Canary", "Preview", "Insider", "Edge", "Stable", "Release", "RC", "LTS"]
        let words = name.split(separator: " ")
        if words.count > 1, let last = words.last {
            if suffixes.contains(String(last)) || Int(last) != nil {
                let base = words.dropLast().joined(separator: " ")
                if base.count > 2 { names.append(base) }
            }
        }
        if name.count > 3, name.contains(" ") {
            names.append(name.replacingOccurrences(of: " ", with: ""))
            names.append(name.replacingOccurrences(of: " ", with: "_"))
            names.append(name.replacingOccurrences(of: " ", with: "-"))
        }
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted && !$0.contains("/") }
    }

    static let commonNames: Set<String> = [
        "music", "notes", "photos", "finder", "safari", "preview", "calendar", "contacts", "messages",
        "reminders", "clock", "weather", "stocks", "books", "news", "podcasts", "voice", "files",
        "store", "system", "helper", "agent", "daemon", "service", "update", "sync", "backup",
        "cloud", "manager", "monitor", "server", "client", "worker", "runner", "launcher",
        "driver", "plugin", "extension", "widget", "utility",
    ]

    static func isCommonName(_ name: String) -> Bool {
        commonNames.contains(name.lowercased())
    }

    static func isReverseDNS(_ id: String) -> Bool {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { !$0.isEmpty } && !id.contains("/") && !id.contains("*")
    }

    /// A folder that holds many apps' data: never offered whole.
    static func isBroadRoot(_ path: String, home: String) -> Bool {
        let broad = [
            "Library/Application Support", "Library/Caches", "Library/Logs", "Library/Preferences",
            "Library/Preferences/ByHost", "Library/Containers", "Library/Group Containers", "Library/WebKit",
            "Library/HTTPStorages", "Library/Application Scripts", "Library/LaunchAgents", ".config", ".cache",
            ".local/share", "Library",
        ]
        if path == home { return true }
        return broad.contains { path == "\(home)/\($0)" || path == "/\($0)" }
    }

    /// A C buffer up to its first NUL.
    static func string(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// `getconf DARWIN_USER_CACHE_DIR`, where some apps keep a per-user cache.
    static func darwinCacheRoot() -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(_CS_DARWIN_USER_CACHE_DIR, &buffer, buffer.count) > 0 else { return nil }
        let path = CareApps.string(buffer)
        return path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
