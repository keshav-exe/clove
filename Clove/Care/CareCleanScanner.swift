import Darwin
import Foundation

/// A rule as found on this Mac.
struct CareCleanFinding: Identifiable, Sendable, Hashable {
    let section: CareCleanSection
    let finding: TempFinding
    /// An app holding these files open. They're skipped while it runs.
    var inUseBy: String?
    /// Built in the last week, or a check-first rule: shown, not ticked.
    var isRecent = false

    var id: String { finding.id }
    var bytes: Int64 { finding.bytes }
    var title: String { finding.spot.title }
    var isSelectedByDefault: Bool { inUseBy == nil && !isRecent && finding.spot.safety == .rebuilt }
}

/// An app that's open, the way the scan sees it.
struct RunningAppName: Sendable, Hashable {
    let bundleID: String
    let name: String
}

enum CareCleanScanner {
    /// Rules that found less than this aren't worth a row.
    static let minimumBytes: Int64 = 1_000_000
    static let orphanAgeDays = 30

    static func scan(
        home: URL = .homeDirectory,
        running: [RunningAppName],
        kept: [String],
        now: Date = .now
    ) -> [CareCleanFinding] {
        let homePath = StorageSafety.trimmedPath(home)
        let keptSet = Set(kept)
        var claims = PathClaims()

        // 1. Expand every rule in order. A path a rule earlier in the list took
        //    is skipped, so the broad cache sweep only gets what's left.
        var planned: [(rule: CareCleanRule, urls: [URL])] = []
        for rule in CareCleanRule.all {
            if Task.isCancelled { return [] }
            var urls: [URL] = []
            for pattern in rule.paths {
                for path in expand(homePath + "/" + pattern) {
                    guard !claims.conflicts(path), !PathClaims.isInside(path, keptSet) else { continue }
                    let url = URL(filePath: path)
                    guard !CareProtection.isProtected(url, home: home) else { continue }
                    claims.claim(path)
                    urls.append(url)
                }
            }
            if !urls.isEmpty { planned.append((rule, urls)) }
        }

        // 2. Size everything at once, across the cores.
        let all = planned.flatMap(\.urls)
        let sizes = DiskUsage.allocated(all)
        if Task.isCancelled { return [] }

        // 3. Put the rows together.
        var findings: [CareCleanFinding] = []
        var cursor = 0
        for (rule, urls) in planned {
            let targets = zip(urls, sizes[cursor..<cursor + urls.count]).compactMap { url, bytes in
                bytes > 0 ? TempTarget(url: url, root: url.deletingLastPathComponent(), bytes: bytes) : nil
            }
            cursor += urls.count
            let total = targets.reduce(Int64(0)) { $0 + $1.bytes }
            guard total >= minimumBytes else { continue }
            let spot = TempSpot(
                id: "care.\(rule.section.rawValue).\(rule.label)",
                title: rule.label,
                symbol: rule.section.symbol,
                what: rule.section.what,
                after: rule.safety == .rebuilt ? "The app makes it again when it needs it." : "Only you know whether you still need these: look first.",
                safety: rule.safety
            )
            let finding = TempFinding(spot: spot, targets: targets.sorted { $0.bytes > $1.bytes })
            findings.append(CareCleanFinding(section: rule.section, finding: finding, inUseBy: holder(of: targets, running: running)))
        }

        if let orphans = orphanedAppData(home: home, kept: kept, claims: claims, now: now) {
            findings.append(orphans)
        }
        return findings
    }

    // MARK: - Running apps

    /// The open app whose bundle ID or name is a folder these files sit in.
    static func holder(of targets: [TempTarget], running: [RunningAppName]) -> String? {
        guard !running.isEmpty else { return nil }
        let ids = Dictionary(running.map { ($0.bundleID.lowercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        let names = Dictionary(running.map { ($0.name.lowercased(), $0.name) }, uniquingKeysWith: { first, _ in first })
        for target in targets.prefix(40) {
            let components = target.url.pathComponents.map { $0.lowercased() }
            for component in components.suffix(4) {
                let bare = (component as NSString).deletingPathExtension
                if let name = ids[component] ?? ids[bare] ?? names[component] { return name }
            }
        }
        return nil
    }

    // MARK: - Orphaned app data

    /// Caches, logs and saved state left by apps that are gone: reverse-DNS
    /// names, not Apple's, no app installed with that bundle ID, untouched for
    /// 30 days.
    static func orphanedAppData(home: URL, kept: [String], claims: PathClaims, now: Date) -> CareCleanFinding? {
        let cutoff = now.addingTimeInterval(-Double(orphanAgeDays) * 86_400)
        let prefixes = ["com.", "org.", "net.", "io."]
        var candidates: [URL] = []
        for folder in ["Library/Caches", "Library/Logs", "Library/Saved Application State", "Library/HTTPStorages", "Library/WebKit"] {
            for child in TempDataScanner.children(of: home.appending(path: folder)) {
                var id = child.lastPathComponent
                for suffix in [".savedState", ".binarycookies", ".plist"] where id.hasSuffix(suffix) {
                    id.removeLast(suffix.count)
                }
                let lower = id.lowercased()
                guard prefixes.contains(where: lower.hasPrefix), !lower.hasPrefix("com.apple."), id.split(separator: ".").count >= 3 else { continue }
                let path = StorageSafety.trimmedPath(child)
                guard !kept.contains(where: { path == $0 || path.hasPrefix($0 + "/") }),
                      !claims.conflicts(path),
                      !CareProtection.isProtected(child, home: home),
                      !CareApps.isInstalled(bundleID: id),
                      modified(child) < cutoff
                else { continue }
                candidates.append(child)
            }
        }
        let targets = zip(candidates, DiskUsage.allocated(candidates)).compactMap { url, bytes in
            bytes > 0 ? TempTarget(url: url, root: url.deletingLastPathComponent(), bytes: bytes) : nil
        }
        let total = targets.reduce(Int64(0)) { $0 + $1.bytes }
        guard total >= minimumBytes else { return nil }
        let spot = TempSpot(
            id: "care.leftovers.orphans", title: "Data from removed apps", symbol: CareCleanSection.leftovers.symbol,
            what: "Caches, logs and saved windows from apps that aren't installed any more, untouched for 30 days.",
            after: "Nothing changes. If you reinstall one of these apps it starts fresh.",
            safety: .rebuilt
        )
        return CareCleanFinding(section: .leftovers, finding: TempFinding(spot: spot, targets: targets.sorted { $0.bytes > $1.bytes }))
    }

    // MARK: - Helpers

    /// Bash-style glob: no dotfiles from `*`, links listed, never followed.
    static func expand(_ pattern: String) -> [String] {
        guard pattern.contains("*") || pattern.contains("?") || pattern.contains("[") else {
            var info = stat()
            return lstat(pattern, &info) == 0 ? [pattern] : []
        }
        var result = glob_t()
        defer { globfree(&result) }
        guard glob(pattern, 0, nil, &result) == 0 else { return [] }
        var paths: [String] = []
        for index in 0..<Int(result.gl_pathc) {
            if let raw = result.gl_pathv[index] { paths.append(String(cString: raw)) }
        }
        return paths
    }

    static func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}

/// Paths already taken by a rule: a path conflicts if it, a folder above it,
/// or anything inside it is taken. Set lookups, one per folder level.
struct PathClaims: Sendable {
    private var claimed: Set<String> = []
    private var ancestors: Set<String> = []

    mutating func claim(_ path: String) {
        claimed.insert(path)
        var parent = (path as NSString).deletingLastPathComponent
        while parent.count > 1, ancestors.insert(parent).inserted {
            parent = (parent as NSString).deletingLastPathComponent
        }
    }

    func conflicts(_ path: String) -> Bool {
        claimed.contains(path) || ancestors.contains(path) || Self.isInside(path, claimed)
    }

    /// `path` is one of `set`, or sits somewhere inside one.
    static func isInside(_ path: String, _ set: Set<String>) -> Bool {
        guard !set.isEmpty else { return false }
        var current = path
        while current.count > 1 {
            if set.contains(current) { return true }
            current = (current as NSString).deletingLastPathComponent
        }
        return false
    }
}
