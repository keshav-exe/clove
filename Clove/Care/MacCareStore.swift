import AppKit
import Foundation
import Observation
import SwiftUI

/// Mac care behind Clove's pages: Clean, Apps (uninstall and slim),
/// Optimize (with Touch ID for sudo), Health and the disk explorer. Anything
/// removed goes to the Trash and into Storage's Recently cleared.
@MainActor
@Observable
final class MacCareStore {
    let storage: StorageStore

    init(storage: StorageStore) {
        self.storage = storage
    }

    var failure: String?

    static func runningApps() -> [RunningAppName] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let id = app.bundleIdentifier, app.activationPolicy != .prohibited else { return nil }
            return RunningAppName(bundleID: id, name: app.localizedName ?? id)
        }
    }

    // MARK: - Clean

    enum ScanState: Equatable { case idle, scanning, done }

    private(set) var cleanState: ScanState = .idle
    /// Rows found so far; scanners add theirs as each one finishes.
    private(set) var cleanItems: [CareCleanFinding] = []
    var cleanSelection: Set<CareCleanFinding.ID> = []
    private(set) var isCleaning = false
    /// The last clean's result, for the line under the header.
    private(set) var lastCleaned: (bytes: Int64, items: Int, failures: Int)?
    private var cleanTask: Task<Void, Never>?

    func scanCleanIfNeeded() {
        guard cleanState == .idle else { return }
        scanClean()
    }

    /// Starts a scan the store owns, so leaving the page doesn't stop it.
    func scanClean() {
        cleanTask?.cancel()
        cleanState = .scanning
        cleanItems = []
        cleanSelection = []
        lastCleaned = nil
        let running = Self.runningApps()
        let kept = storage.kept
        cleanTask = Task { [weak self] in
            await withTaskGroup(of: [CareCleanFinding].self) { group in
                group.addTask { CareCleanScanner.scan(running: running, kept: kept) }
                group.addTask { CarePurge.scan(kept: kept) }
                group.addTask { CareInstallers.scan(kept: kept) }
                for await rows in group {
                    guard let self, !Task.isCancelled else { continue }
                    self.cleanItems += rows
                    self.cleanSelection.formUnion(rows.filter(\.isSelectedByDefault).map(\.id))
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.cleanState = .done
        }
    }

    func cleanFindings(in section: CareCleanSection) -> [CareCleanFinding] {
        cleanItems.filter { $0.section == section }.sorted { $0.bytes > $1.bytes }
    }

    var selectedCleanBytes: Int64 {
        cleanItems.filter { cleanSelection.contains($0.id) }.reduce(0) { $0 + $1.bytes }
    }

    func clean() async {
        guard !isCleaning, cleanState == .done else { return }
        let findings = cleanItems
        let chosen = findings.filter { cleanSelection.contains($0.id) && $0.inUseBy == nil }
        guard !chosen.isEmpty else { return }
        isCleaning = true
        let targets = chosen.flatMap(\.finding.targets)
        let result = await Task.detached(priority: .userInitiated) {
            var moves: [StorageSafety.Move] = []
            var failures = 0
            for target in targets {
                // Checked again now, not just at scan time.
                guard !CareProtection.isProtected(target.url) else { continue }
                let moved = StorageSafety.trash(target.url, inside: target.root, emptyingFolder: false)
                moves += moved.moves
                failures += moved.failures
            }
            return (moves, failures)
        }.value
        let movedPaths = Set(result.0.map { StorageSafety.trimmedPath($0.original) })
        let bytes = targets.filter { movedPaths.contains(StorageSafety.trimmedPath($0.url)) }.reduce(Int64(0)) { $0 + $1.bytes }
        storage.recordMoves(title: "Clean · \(chosen.count) item\(chosen.count == 1 ? "" : "s")", bytes: bytes, moves: result.0)
        lastCleaned = (bytes, chosen.count, result.1)
        let cleanedIDs = Set(chosen.map(\.id))
        withAnimation(.easeOut(duration: 0.35)) {
            cleanItems = findings.filter { !cleanedIDs.contains($0.id) }
        }
        cleanSelection.subtract(cleanedIDs)
        isCleaning = false
    }

    // MARK: - Apps

    private(set) var apps: Loadable<[CareApp]> = .idle
    var appSelection: CareApp.ID?
    private(set) var leftovers: [CareApp.ID: [CareLeftover]] = [:]
    private(set) var slimCandidates: [CareApp.ID: CareSlimCandidate] = [:]
    private(set) var isUninstalling = false
    private(set) var slimming: CareApp.ID?

    func loadAppsIfNeeded() async {
        guard case .idle = apps else { return }
        await loadApps()
    }

    func loadApps() async {
        apps = .loading
        let list = await Task.detached(priority: .utility) { CareApps.installed() }.value
        apps = .loaded(list)
        // Sizes fill in after the list shows.
        let sized = await Task.detached(priority: .utility) {
            zip(list, DiskUsage.allocated(list.map(\.url))).map { app, bytes in
                var sized = app
                sized.bytes = bytes
                return sized
            }
        }.value
        apps = .loaded(sized)
    }

    var selectedApp: CareApp? {
        guard let id = appSelection else { return nil }
        return apps.value?.first { $0.id == id }
    }

    func inspect(_ app: CareApp) async {
        let running = Self.runningApps()
        async let found = Task.detached(priority: .userInitiated) { CareApps.leftovers(of: app) }.value
        async let slim = Task.detached(priority: .utility) { CareSlim.isAppleSilicon ? CareSlim.candidate(for: app, running: running) : nil }.value
        leftovers[app.id] = await found
        slimCandidates[app.id] = await slim
    }

    /// Quits nothing on its own: an open app is reported, and the person quits it.
    func uninstall(_ app: CareApp) async {
        guard !isUninstalling else { return }
        if Self.runningApps().contains(where: { $0.bundleID == app.bundleID }) {
            failure = "Quit \(app.name) first, then uninstall it."
            return
        }
        isUninstalling = true
        defer { isUninstalling = false }
        let files = leftovers[app.id] ?? CareApps.leftovers(of: app)
        let user = files.filter { !$0.needsAdmin }
        let system = files.filter(\.needsAdmin)

        let result = await Task.detached(priority: .userInitiated) { () -> (moves: [StorageSafety.Move], failures: Int) in
            var moves: [StorageSafety.Move] = []
            var failures = 0
            // Stop its login agents before their files go.
            for file in user where file.url.path(percentEncoded: false).contains("/Library/LaunchAgents/") {
                CareOptimizer.shell("/bin/launchctl", ["bootout", "gui/\(getuid())", file.url.path(percentEncoded: false)])
            }
            for url in [app.url] + user.map(\.url) {
                var trashed: NSURL?
                if (try? FileManager.default.trashItem(at: url, resultingItemURL: &trashed)) != nil, let trashed = trashed as URL? {
                    moves.append(.init(original: url, trashed: trashed))
                } else if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                    failures += 1
                }
            }
            return (moves, failures)
        }.value

        var appGone = result.moves.contains { $0.original == app.url }
        if !appGone {
            // Apps installed by a package are often root's: Finder asks for a password.
            appGone = await withCheckedContinuation { continuation in
                NSWorkspace.shared.recycle([app.url]) { _, error in continuation.resume(returning: error == nil) }
            }
        }

        var systemNote = ""
        if !system.isEmpty {
            let paths = system.map { "'" + $0.url.path(percentEncoded: false).replacingOccurrences(of: "'", with: "'\\''") + "'" }
            let daemons = system.filter { $0.url.path(percentEncoded: false).contains("/Library/Launch") }
            let bootout = daemons.map { "/bin/launchctl bootout system '\($0.url.path(percentEncoded: false))' 2>/dev/null" }
            let command = (bootout + ["/bin/rm -rf " + paths.joined(separator: " ")]).joined(separator: "; ")
            let outcome = await Task.detached { CareAdmin.run([("system", command)]) }.value
            switch outcome {
            case .finished: systemNote = ""
            case .cancelled: systemNote = " \(system.count) system file\(system.count == 1 ? "" : "s") were left: they need your password."
            case .failed: systemNote = " Some system files couldn't be removed."
            }
        }

        let bytes = app.bytes + user.reduce(0) { $0 + $1.bytes }
        storage.recordMoves(title: "Uninstall \(app.name)", bytes: bytes, moves: result.moves)
        if !appGone {
            failure = "\(app.name) couldn't be moved to the Trash." + systemNote
        } else if result.failures > 0 || !systemNote.isEmpty {
            failure = "\(app.name) is in the Trash." + (result.failures > 0 ? " \(result.failures) leftover\(result.failures == 1 ? "" : "s") couldn't be moved." : "") + systemNote
        }
        if appGone, var list = apps.value {
            list.removeAll { $0.id == app.id }
            apps = .loaded(list)
            appSelection = nil
            leftovers[app.id] = nil
        }
    }

    func slim(_ app: CareApp) async {
        guard slimming == nil else { return }
        slimming = app.id
        defer { slimming = nil }
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try CareSlim.slim(app) { MacCareStore.runningAppsOffMain() }
            }.value
            if let trashed = result.trashed {
                storage.recordMoves(title: "Intel code from \(app.name)", bytes: result.saved, moves: [.init(original: app.url, trashed: trashed)])
            }
            slimCandidates[app.id] = CareSlimCandidate(app: app, intelBytes: 0, skipReason: "Already slim")
            if var list = apps.value, let index = list.firstIndex(where: { $0.id == app.id }) {
                list[index].bytes = max(0, list[index].bytes - result.saved)
                apps = .loaded(list)
            }
        } catch {
            failure = "Couldn't slim \(app.name). \(error.localizedDescription)"
        }
    }

    nonisolated static func runningAppsOffMain() -> [RunningAppName] {
        // NSWorkspace's list is safe to read from any thread.
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let id = app.bundleIdentifier else { return nil }
            return RunningAppName(bundleID: id, name: app.localizedName ?? id)
        }
    }

    // MARK: - Optimize

    var optimizeSelection: Set<CareOptimizeTask> = Set(CareOptimizeTask.allCases).subtracting([.quarantineCleanup])
    private(set) var optimizing: CareOptimizeTask?
    private(set) var isOptimizing = false
    private(set) var optimizeResults: [CareOptimizeTask: CareOptimizeResult] = [:]
    /// The tasks the last run set out to do, in order.
    private(set) var optimizeQueue: [CareOptimizeTask] = []
    private(set) var touchIDEnabled = CareTouchID.isEnabled
    private(set) var isChangingTouchID = false

    func optimize() async {
        guard !isOptimizing else { return }
        isOptimizing = true
        optimizeResults = [:]
        let tasks = CareOptimizeTask.allCases.filter { optimizeSelection.contains($0) }
        optimizeQueue = tasks
        let running = Self.runningApps()
        let results = await Task.detached(priority: .userInitiated) {
            await CareOptimizer.run(tasks, running: running) { [weak self] task in
                Task { @MainActor in self?.optimizing = task }
            } finished: { [weak self] task, result in
                Task { @MainActor in
                    guard let self, self.isOptimizing else { return }
                    withAnimation(.easeOut(duration: 0.25)) { self.optimizeResults[task] = result }
                }
            }
        }.value
        optimizeResults = results
        optimizing = nil
        isOptimizing = false
    }

    func setTouchID(_ enabled: Bool) async {
        guard !isChangingTouchID else { return }
        isChangingTouchID = true
        let outcome = await Task.detached { CareTouchID.set(enabled: enabled) }.value
        if case .failed(let message) = outcome { failure = "Couldn't change Touch ID for sudo. \(message)" }
        touchIDEnabled = CareTouchID.isEnabled
        isChangingTouchID = false
    }

    // MARK: - Health

    private let sampler = CareHealthSampler()
    /// The last three minutes, oldest first. Shared by every page that shows it.
    private(set) var healthHistory: [CareHealthSnapshot] = []

    /// Samples every two seconds while a page showing it is open; stops when the view goes.
    func watchHealth() async {
        let sampler = sampler
        // The first sample only primes the rates.
        _ = await Task.detached(priority: .utility) { sampler.sample() }.value
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { break }
            let snapshot = await Task.detached(priority: .utility) { sampler.sample() }.value
            // A gap would draw as if nothing happened in between: start over.
            if let last = healthHistory.last, snapshot.at.timeIntervalSince(last.at) > 10 { healthHistory = [] }
            healthHistory = healthHistory.suffix(CareHealthSnapshot.historyCapacity - 1) + [snapshot]
        }
    }

    // MARK: - Notch

    /// Each presentation starts with a fresh CPU baseline. Deliver each sample
    /// directly, including consecutive identical readings, to the visible meter.
    func watchVitals(_ receive: (CareVitals) -> Void) async {
        let sampler = CareHealthSampler()
        _ = await Task.detached(priority: .utility) { sampler.glance() }.value
        var interval = Duration.milliseconds(600)
        while !Task.isCancelled {
            do { try await Task.sleep(for: interval) } catch { return }
            let sample = await Task.detached(priority: .utility) { sampler.glance() }.value
            guard !Task.isCancelled else { return }
            receive(sample)
            interval = .seconds(3)
        }
    }

    /// The one quick task running from the notch, and how the last one went.
    private(set) var quickTask: CareOptimizeTask?
    private(set) var quickResults: [CareOptimizeTask: CareOptimizeResult] = [:]

    /// Runs one maintenance task on its own, as from a notch shortcut.
    func runQuick(_ task: CareOptimizeTask) async {
        guard quickTask == nil, !isOptimizing else { return }
        quickTask = task
        let running = Self.runningApps()
        let results = await Task.detached(priority: .userInitiated) {
            await CareOptimizer.run([task], running: running, progress: { _ in })
        }.value
        quickResults[task] = results[task]
        quickTask = nil
    }

    // MARK: - Explorer

    private let analyzer = CareAnalyzer()
    private(set) var explorerPath: [URL] = [.homeDirectory]
    private(set) var listing: Loadable<CareDiskListing> = .idle
    private var explorerTask: Task<Void, Never>?

    var explorerFolder: URL { explorerPath.last ?? .homeDirectory }

    func openExplorer(_ folder: URL? = nil, refresh: Bool = false) {
        if let folder {
            if let index = explorerPath.firstIndex(of: folder) {
                explorerPath.removeSubrange((index + 1)...)
            } else {
                explorerPath.append(folder)
            }
        }
        let target = explorerFolder
        explorerTask?.cancel()
        listing = .loading
        explorerTask = Task { [analyzer] in
            let result = await analyzer.listing(of: target, refresh: refresh)
            guard !Task.isCancelled else { return }
            listing = .loaded(result)
        }
    }

    func explorerRoot(_ root: URL) {
        explorerPath = [root]
        openExplorer()
    }

    func trashFromExplorer(_ entry: CareDiskEntry) async {
        guard !CareProtection.isProtected(entry.url) else {
            failure = "Clove keeps “\(entry.name)”: tools depend on it."
            return
        }
        var trashed: NSURL?
        do {
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: &trashed)
        } catch {
            failure = "Couldn't move “\(entry.name)” to the Trash. \(error.localizedDescription)"
            return
        }
        if let trashed = trashed as URL? {
            storage.recordMoves(title: entry.name, bytes: entry.bytes, moves: [.init(original: entry.url, trashed: trashed)])
        }
        await analyzer.invalidate(entry.url)
        if case .loaded(let current) = listing {
            listing = .loaded(CareDiskListing(folder: current.folder, entries: current.entries.filter { $0.id != entry.id }))
        }
    }
}
