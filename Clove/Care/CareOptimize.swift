import AppKit
import Foundation

/// One maintenance task.
enum CareOptimizeTask: String, CaseIterable, Identifiable, Sendable {
    case cacheRefresh
    case savedStateCleanup
    case fixBrokenConfigs
    case networkOptimization
    case sqliteVacuum
    case preventNetworkDSStore
    case legacyOverrides
    case networkStack
    case permissionsRepair
    case spotlightIndex
    case spotlightOrphanRules
    case periodicMaintenance
    case sharedFileListRepair
    case diskVerify
    case quarantineCleanup
    case launchAgentsAudit
    case notificationCleanup
    case usageDataCleanup

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cacheRefresh: "Refresh thumbnails and icons"
        case .savedStateCleanup: "Remove window states over 30 days old"
        case .fixBrokenConfigs: "Move broken preferences to the Trash"
        case .networkOptimization: "Flush the DNS cache"
        case .sqliteVacuum: "Compact Mail, Messages and Safari"
        case .preventNetworkDSStore: "Stop .DS_Store on shared drives"
        case .legacyOverrides: "Remove old tweak-tool overrides"
        case .networkStack: "Flush network routes"
        case .permissionsRepair: "Repair home folder permissions"
        case .spotlightIndex: "Rebuild Spotlight if it's slow"
        case .spotlightOrphanRules: "Remove Spotlight rules of deleted apps"
        case .periodicMaintenance: "Run overdue macOS maintenance"
        case .sharedFileListRepair: "Repair Finder favorites and recents"
        case .diskVerify: "Check the startup disk"
        case .quarantineCleanup: "Clear Gatekeeper's download record"
        case .launchAgentsAudit: "Find broken login agents"
        case .notificationCleanup: "Delete notifications over 30 days old"
        case .usageDataCleanup: "Delete app-usage data over 90 days old"
        }
    }

    var detail: String {
        switch self {
        case .cacheRefresh: "Refresh QuickLook thumbnails and the icon services cache."
        case .savedStateCleanup: "Remove saved window states older than 30 days."
        case .fixBrokenConfigs: "Find third-party preference files that no longer parse and move them to the Trash."
        case .networkOptimization: "Flush the DNS cache. Skipped while a VPN is connected."
        case .sqliteVacuum: "Compact Mail, Messages and Safari databases. Skipped while those apps are open."
        case .preventNetworkDSStore: "Stop Finder writing .DS_Store files on network and USB drives."
        case .legacyOverrides: "Remove hidden App Nap and disk-image verification overrides left by old tweak tools."
        case .networkStack: "Flush the routing table and ARP cache to clear stale network paths."
        case .permissionsRepair: "Reset permissions on your home folder."
        case .spotlightIndex: "Rebuild the index, only if search is measurably slow."
        case .spotlightOrphanRules: "Remove Spotlight rules for apps that aren't installed."
        case .periodicMaintenance: "Run macOS's daily, weekly and monthly scripts if they're stale."
        case .sharedFileListRepair: "Repair corrupted Finder favorites and recent-document lists."
        case .diskVerify: "Verify the startup volume's file system."
        case .quarantineCleanup: "Clear Gatekeeper's record of everything you've downloaded."
        case .launchAgentsAudit: "Find login agents whose program no longer exists."
        case .notificationCleanup: "Delete delivered notifications older than 30 days."
        case .usageDataCleanup: "Delete app-usage tracking data older than 90 days."
        }
    }

    var symbol: String {
        switch self {
        case .cacheRefresh: "eye"
        case .savedStateCleanup: "macwindow.on.rectangle"
        case .fixBrokenConfigs: "wrench.adjustable"
        case .networkOptimization: "network"
        case .sqliteVacuum: "cylinder.split.1x2"
        case .preventNetworkDSStore: "externaldrive.badge.xmark"
        case .legacyOverrides: "slider.horizontal.3"
        case .networkStack: "point.3.connected.trianglepath.dotted"
        case .permissionsRepair: "lock.shield"
        case .spotlightIndex: "magnifyingglass"
        case .spotlightOrphanRules: "text.magnifyingglass"
        case .periodicMaintenance: "calendar.badge.clock"
        case .sharedFileListRepair: "sidebar.left"
        case .diskVerify: "internaldrive"
        case .quarantineCleanup: "checkmark.shield"
        case .launchAgentsAudit: "power"
        case .notificationCleanup: "bell"
        case .usageDataCleanup: "chart.bar"
        }
    }

    /// Runs as root, through one macOS password prompt for the whole batch.
    var needsAdmin: Bool {
        switch self {
        case .networkOptimization, .networkStack, .permissionsRepair, .spotlightIndex, .periodicMaintenance: true
        default: false
        }
    }

    /// Reads databases macOS keeps private: needs Full Disk Access.
    var needsFullDiskAccess: Bool {
        switch self {
        case .sqliteVacuum, .usageDataCleanup, .notificationCleanup: true
        default: false
        }
    }
}

/// What a task did.
struct CareOptimizeResult: Sendable, Hashable {
    enum Status: Sendable { case done, skipped, failed }
    let status: Status
    let message: String
    /// Files a report task found, to show in Finder.
    var paths: [URL] = []

    static func done(_ message: String, _ paths: [URL] = []) -> Self { .init(status: .done, message: message, paths: paths) }
    static func skipped(_ message: String) -> Self { .init(status: .skipped, message: message) }
    static func failed(_ message: String) -> Self { .init(status: .failed, message: message) }
}

enum CareOptimizer {
    static let home = URL.homeDirectory

    /// Runs the tasks: user tasks one by one, root tasks in one prompt at the end.
    static func run(
        _ tasks: [CareOptimizeTask], running: [RunningAppName],
        progress: @Sendable (CareOptimizeTask) -> Void,
        finished: @Sendable (CareOptimizeTask, CareOptimizeResult) -> Void = { _, _ in }
    ) async -> [CareOptimizeTask: CareOptimizeResult] {
        var results: [CareOptimizeTask: CareOptimizeResult] = [:]
        var adminCommands: [(CareOptimizeTask, String)] = []

        for task in tasks {
            if Task.isCancelled { break }
            progress(task)
            if task.needsAdmin {
                switch adminCommand(for: task) {
                case .success(let command): adminCommands.append((task, command))
                case .failure(let skip):
                    results[task] = skip.result
                    finished(task, skip.result)
                }
            } else {
                let result = runUser(task, running: running)
                results[task] = result
                finished(task, result)
            }
        }

        if !adminCommands.isEmpty {
            let outcome = CareAdmin.run(adminCommands.map { ($0.0.rawValue, $0.1) })
            for (task, _) in adminCommands {
                switch outcome {
                case .cancelled: results[task] = .skipped("Needs your password")
                case .failed(let message): results[task] = .failed(message)
                case .finished(let statuses):
                    results[task] = statuses[task.rawValue] == 0 ? .done(adminSuccess(task)) : .failed("macOS reported an error")
                }
                if let result = results[task] { finished(task, result) }
            }
        }
        return results
    }

    // MARK: - User tasks

    static func runUser(_ task: CareOptimizeTask, running: [RunningAppName]) -> CareOptimizeResult {
        switch task {
        case .cacheRefresh:
            let first = shell("/usr/bin/qlmanage", ["-r", "cache"])
            let second = shell("/usr/bin/qlmanage", ["-r"])
            return first.status == 0 || second.status == 0 ? .done("QuickLook caches rebuilt") : .failed("qlmanage didn't respond")

        case .savedStateCleanup:
            let folder = home.appending(path: "Library/Saved Application State")
            let cutoff = Date.now.addingTimeInterval(-30 * 86_400)
            let runningIDs = Set(running.map(\.bundleID))
            let old = TempDataScanner.children(of: folder).filter { url in
                let id = url.deletingPathExtension().lastPathComponent
                return url.pathExtension == "savedState" && !runningIDs.contains(id) && CareCleanScanner.modified(url) < cutoff
            }
            let moved = old.filter { (try? FileManager.default.trashItem(at: $0, resultingItemURL: nil)) != nil }
            return moved.isEmpty ? .skipped("No saved states older than 30 days") : .done("\(moved.count) old saved state\(moved.count == 1 ? "" : "s") moved to the Trash")

        case .fixBrokenConfigs:
            let folder = home.appending(path: "Library/Preferences")
            let broken = TempDataScanner.children(of: folder).filter { url in
                guard url.pathExtension == "plist", !url.lastPathComponent.hasPrefix("com.apple."), !url.lastPathComponent.hasPrefix(".GlobalPreferences") else { return false }
                guard let data = try? Data(contentsOf: url), !data.isEmpty else { return false }
                return (try? PropertyListSerialization.propertyList(from: data, format: nil)) == nil
            }
            let moved = broken.filter { (try? FileManager.default.trashItem(at: $0, resultingItemURL: nil)) != nil }
            return moved.isEmpty ? .skipped("All preference files are healthy") : .done("\(moved.count) corrupted preference file\(moved.count == 1 ? "" : "s") moved to the Trash", moved)

        case .sqliteVacuum:
            let blocking = ["com.apple.mail", "com.apple.MobileSMS", "com.apple.Safari"]
            let open = running.filter { blocking.contains($0.bundleID) }.map(\.name)
            var databases = CareCleanScanner.expand(home.path(percentEncoded: false) + "/Library/Mail/V*/MailData/Envelope Index")
            databases += ["Library/Messages/chat.db", "Library/Safari/History.db", "Library/Safari/TopSites.db"].map { home.appending(path: $0).path(percentEncoded: false) }
            var saved: Int64 = 0
            var compacted = 0
            var unreadable = 0
            for path in databases where FileManager.default.fileExists(atPath: path) {
                let url = URL(filePath: path)
                if path.contains("/Mail/"), open.contains(where: { $0 == "Mail" }) { continue }
                if path.contains("/Messages/"), open.contains(where: { $0 == "Messages" }) { continue }
                if path.contains("/Safari/"), open.contains(where: { $0 == "Safari" }) { continue }
                guard isSQLite(url) else { unreadable += 1; continue }
                guard sqlite(path, "PRAGMA integrity_check;").output.trimmingCharacters(in: .whitespacesAndNewlines) == "ok" else { continue }
                let before = TempDataScanner.allocatedSize(of: url)
                if sqlite(path, "VACUUM;").status == 0 {
                    compacted += 1
                    saved += max(0, before - TempDataScanner.allocatedSize(of: url))
                }
            }
            if compacted == 0 {
                if !open.isEmpty { return .skipped("Quit \(ListFormatter.localizedString(byJoining: open)) first") }
                return .skipped(unreadable > 0 ? "Needs Full Disk Access" : "Databases already compact")
            }
            return .done("\(compacted) database\(compacted == 1 ? "" : "s") compacted, \(StorageFormat.gb(saved)) saved")

        case .preventNetworkDSStore:
            let a = shell("/usr/bin/defaults", ["write", "com.apple.desktopservices", "DSDontWriteNetworkStores", "-bool", "true"])
            let b = shell("/usr/bin/defaults", ["write", "com.apple.desktopservices", "DSDontWriteUSBStores", "-bool", "true"])
            return a.status == 0 && b.status == 0 ? .done("Finder won't write .DS_Store on shared and USB drives") : .failed("Couldn't write Finder's preference")

        case .legacyOverrides:
            var removed: [String] = []
            if shell("/usr/bin/defaults", ["read", "-g", "NSAppSleepDisabled"]).output.trimmingCharacters(in: .whitespacesAndNewlines) == "1",
               shell("/usr/bin/defaults", ["delete", "-g", "NSAppSleepDisabled"]).status == 0 {
                removed.append("App Nap override")
            }
            for key in ["skip-verify", "skip-verify-locked", "skip-verify-remote"] {
                let value = shell("/usr/bin/defaults", ["read", "com.apple.frameworks.diskimages", key]).output.trimmingCharacters(in: .whitespacesAndNewlines)
                if value == "1" || value.lowercased() == "true", shell("/usr/bin/defaults", ["delete", "com.apple.frameworks.diskimages", key]).status == 0 {
                    removed.append(key)
                }
            }
            return removed.isEmpty ? .skipped("No legacy overrides set") : .done("Removed \(ListFormatter.localizedString(byJoining: removed))")

        case .spotlightOrphanRules:
            let domain = "com.apple.Spotlight"
            guard let defaults = UserDefaults(suiteName: domain), let rules = defaults.array(forKey: "EnabledPreferenceRules") as? [String] else {
                return .skipped("No Spotlight rules")
            }
            let keep = rules.filter { rule in
                guard CareApps.isReverseDNS(rule), !rule.hasPrefix("com.apple."), !rule.hasPrefix("System.") else { return true }
                return CareApps.isInstalled(bundleID: rule)
            }
            guard keep.count < rules.count else { return .skipped("Every rule belongs to an installed app") }
            let status = shell("/usr/bin/defaults", ["write", domain, "EnabledPreferenceRules", "-array"] + keep).status
            return status == 0 ? .done("Removed \(rules.count - keep.count) rule\(rules.count - keep.count == 1 ? "" : "s")") : .failed("Couldn't write Spotlight's preferences")

        case .sharedFileListRepair:
            let folder = home.appending(path: "Library/Application Support/com.apple.sharedfilelist")
            guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return .skipped("No shared file lists") }
            var broken: [URL] = []
            for case let url as URL in walker where url.pathExtension.hasPrefix("sfl") {
                guard let data = try? Data(contentsOf: url), !data.isEmpty else { continue }
                if (try? PropertyListSerialization.propertyList(from: data, format: nil)) == nil { broken.append(url) }
            }
            let moved = broken.filter { (try? FileManager.default.trashItem(at: $0, resultingItemURL: nil)) != nil }
            if !moved.isEmpty { _ = shell("/usr/bin/killall", ["sharedfilelistd"]) }
            return moved.isEmpty ? .skipped("All lists are healthy") : .done("\(moved.count) corrupted list\(moved.count == 1 ? "" : "s") reset")

        case .diskVerify:
            let result = shell("/usr/sbin/diskutil", ["verifyVolume", "/"], timeout: 300)
            if result.status == 0 { return .done("The startup volume looks healthy") }
            if result.output.localizedCaseInsensitiveContains("permission") || result.output.localizedCaseInsensitiveContains("root") {
                return .skipped("macOS needs an administrator for this check")
            }
            return .failed("Disk issues found. Run First Aid in Disk Utility.")

        case .quarantineCleanup:
            let db = home.appending(path: "Library/Preferences/com.apple.LaunchServices.QuarantineEventsV2").path(percentEncoded: false)
            guard FileManager.default.fileExists(atPath: db) else { return .skipped("No download history") }
            let count = Int(sqlite(db, "SELECT COUNT(*) FROM LSQuarantineEvent;").output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            guard count > 0 else { return .skipped("No download history") }
            return sqlite(db, "DELETE FROM LSQuarantineEvent; VACUUM;").status == 0 ? .done("Cleared \(count.formatted()) download record\(count == 1 ? "" : "s")") : .failed("Couldn't open the history database")

        case .launchAgentsAudit:
            let folder = home.appending(path: "Library/LaunchAgents")
            let broken = TempDataScanner.children(of: folder).filter { url in
                guard url.pathExtension == "plist", let plist = NSDictionary(contentsOf: url) else { return false }
                let program = (plist["Program"] as? String) ?? (plist["ProgramArguments"] as? [String])?.first
                guard let program, program.hasPrefix("/") else { return false }
                return !FileManager.default.fileExists(atPath: program)
            }
            return broken.isEmpty ? .done("Every login agent points at a program that exists") : .done("\(broken.count) agent\(broken.count == 1 ? "" : "s") point\(broken.count == 1 ? "s" : "") at a missing program", broken)

        case .notificationCleanup:
            guard let db = notificationDatabase() else { return .skipped("Needs Full Disk Access") }
            let result = sqlite(db, "DELETE FROM record WHERE delivered_date < strftime('%s','now','-30 days'); VACUUM;")
            guard result.status == 0 else { return .skipped("Needs Full Disk Access") }
            _ = shell("/bin/launchctl", ["kill", "SIGTERM", "gui/\(getuid())/com.apple.usernoted"])
            return .done("Delivered notifications older than 30 days removed")

        case .usageDataCleanup:
            let db = home.appending(path: "Library/Application Support/Knowledge/knowledgeC.db").path(percentEncoded: false)
            guard FileManager.default.isReadableFile(atPath: db) else { return .skipped("Needs Full Disk Access") }
            let result = sqlite(db, "DELETE FROM ZOBJECT WHERE ZCREATIONDATE < (strftime('%s','now','-90 days') - strftime('%s','2001-01-01')); VACUUM;")
            return result.status == 0 ? .done("Usage data older than 90 days removed") : .skipped("Needs Full Disk Access")

        case .networkOptimization, .networkStack, .permissionsRepair, .spotlightIndex, .periodicMaintenance:
            return .failed("Needs an administrator")
        }
    }

    // MARK: - Root tasks

    struct Skip: Error { let result: CareOptimizeResult }

    static func adminCommand(for task: CareOptimizeTask) -> Result<String, Skip> {
        switch task {
        case .networkOptimization:
            if isVPNConnected() { return .failure(Skip(result: .skipped("A VPN is connected"))) }
            return .success("/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder")
        case .networkStack:
            guard shell("/sbin/route", ["-n", "get", "default"]).status == 0 else { return .failure(Skip(result: .skipped("No network connection"))) }
            return .success("/sbin/route -n flush >/dev/null; /usr/sbin/arp -a -d >/dev/null")
        case .permissionsRepair:
            return .success("/usr/sbin/diskutil resetUserPermissions / \(getuid())")
        case .spotlightIndex:
            let status = shell("/usr/bin/mdutil", ["-s", "/"]).output
            if status.localizedCaseInsensitiveContains("disabled") { return .failure(Skip(result: .skipped("Indexing is turned off"))) }
            let started = Date.now
            _ = shell("/usr/bin/mdfind", ["kMDItemFSName == 'Applications'"], timeout: 15)
            let seconds = Date.now.timeIntervalSince(started)
            guard seconds > 3 else { return .failure(Skip(result: .skipped("Search is fast (\(String(format: "%.1f", seconds)) s)"))) }
            return .success("/usr/bin/mdutil -E /")
        case .periodicMaintenance:
            guard FileManager.default.isExecutableFile(atPath: "/usr/sbin/periodic") else { return .failure(Skip(result: .skipped("Not on this version of macOS"))) }
            let daily = URL(filePath: "/var/log/daily.out")
            if CareCleanScanner.modified(daily) > Date.now.addingTimeInterval(-7 * 86_400) { return .failure(Skip(result: .skipped("Ran in the last week"))) }
            return .success("/usr/sbin/periodic daily weekly monthly")
        default:
            return .failure(Skip(result: .failed("Not a root task")))
        }
    }

    static func adminSuccess(_ task: CareOptimizeTask) -> String {
        switch task {
        case .networkOptimization: "DNS cache flushed"
        case .networkStack: "Routing table and ARP cache flushed"
        case .permissionsRepair: "Home folder permissions reset"
        case .spotlightIndex: "Spotlight is rebuilding its index"
        case .periodicMaintenance: "Daily, weekly and monthly scripts ran"
        default: "Done"
        }
    }

    // MARK: - Helpers

    static func notificationDatabase() -> String? {
        let group = home.appending(path: "Library/Group Containers/group.com.apple.usernoted/db2/db").path(percentEncoded: false)
        if FileManager.default.isReadableFile(atPath: group) { return group }
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        if confstr(_CS_DARWIN_USER_DIR, &buffer, buffer.count) > 0 {
            let path = CareApps.string(buffer) + "com.apple.notificationcenter/db2/db"
            if FileManager.default.isReadableFile(atPath: path) { return path }
        }
        return nil
    }

    static func isVPNConnected() -> Bool {
        shell("/usr/sbin/scutil", ["--nc", "list"]).output.contains("(Connected)")
    }

    static func isSQLite(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let header = (try? handle.read(upToCount: 16)) ?? Data()
        return header.starts(with: Data("SQLite format 3".utf8))
    }

    static func sqlite(_ path: String, _ sql: String) -> (status: Int32, output: String) {
        shell("/usr/bin/sqlite3", [path, sql], timeout: 120)
    }

    /// Runs a tool and waits, up to `timeout` seconds.
    @discardableResult
    static func shell(_ tool: String, _ arguments: [String], timeout: TimeInterval = 30) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, "") }
        let deadline = DispatchTime.now() + timeout
        DispatchQueue.global().asyncAfter(deadline: deadline) { [weak process] in
            if process?.isRunning == true { process?.terminate() }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

// MARK: - Administrator commands

/// Runs shell commands as root through macOS's own password prompt
/// (`do shell script … with administrator privileges`). The person types the
/// password into macOS; Clove never sees it.
enum CareAdmin {
    enum Outcome: Sendable {
        case cancelled
        case failed(String)
        /// Each labelled command's exit status.
        case finished([String: Int32])
    }

    static func run(_ commands: [(label: String, command: String)]) -> Outcome {
        // Each command runs in a subshell; its status is echoed under its label.
        let script = commands.map { "( \($0.command) ) >/dev/null 2>&1; echo \"\($0.label)=$?\"" }.joined(separator: "; ")
        let escaped = script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let apple = "do shell script \"\(escaped)\" with administrator privileges"
        let result = CareOptimizer.shell("/usr/bin/osascript", ["-e", apple], timeout: 900)
        if result.status != 0 {
            // -128 is "User canceled."
            return result.output.contains("-128") ? .cancelled : .failed(result.output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var statuses: [String: Int32] = [:]
        for line in result.output.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2, let code = Int32(parts[1]) { statuses[String(parts[0])] = code }
        }
        return .finished(statuses)
    }
}

// MARK: - Touch ID for sudo

/// Lets `sudo` in Terminal accept Touch ID, through
/// /etc/pam.d/sudo_local so macOS updates keep it.
enum CareTouchID {
    static let localFile = "/etc/pam.d/sudo_local"
    static let line = "auth       sufficient     pam_tid.so"

    static var isAvailable: Bool {
        FileManager.default.fileExists(atPath: "/usr/lib/pam/pam_tid.so.2") || FileManager.default.fileExists(atPath: "/usr/lib/pam/pam_tid.so")
    }

    static var isEnabled: Bool {
        for path in [localFile, "/etc/pam.d/sudo"] {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            let enabled = text.split(whereSeparator: \.isNewline).contains { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return !trimmed.hasPrefix("#") && trimmed.contains("pam_tid.so")
            }
            if enabled { return true }
        }
        return false
    }

    /// Writes or clears sudo_local with root's permissions. True if it worked.
    static func set(enabled: Bool) -> CareAdmin.Outcome {
        let command: String
        if enabled {
            command = """
            f=\(localFile); t=$(/usr/bin/mktemp); \
            if [ -f "$f" ]; then /usr/bin/grep -v 'pam_tid.so' "$f" > "$t"; else echo '# sudo_local: local customizations for sudo' > "$t"; fi; \
            echo '\(line)' >> "$t"; /usr/bin/install -m 444 -o root -g wheel "$t" "$f"; /bin/rm -f "$t"
            """
        } else {
            command = """
            f=\(localFile); t=$(/usr/bin/mktemp); \
            [ -f "$f" ] && /usr/bin/grep -v 'pam_tid.so' "$f" > "$t" && /usr/bin/install -m 444 -o root -g wheel "$t" "$f"; /bin/rm -f "$t"
            """
        }
        return CareAdmin.run([("touchid", command)])
    }
}
