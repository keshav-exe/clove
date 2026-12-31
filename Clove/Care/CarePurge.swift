import Foundation

enum CarePurge {
    static let targets: Set<String> = [
        "node_modules", "target", "build", "dist", "venv", ".venv", ".pytest_cache", ".mypy_cache",
        ".tox", ".nox", ".ruff_cache", ".gradle", ".terragrunt-cache", "__pycache__", ".next", ".nuxt",
        ".output", "vendor", "bin", "obj", ".turbo", ".parcel-cache", ".dart_tool", ".zig-cache", "zig-out",
        ".angular", ".svelte-kit", ".astro", "coverage", "DerivedData", "Pods", ".cxx", ".expo", ".build",
    ]

    static let searchPaths = [
        "www", "dev", "Projects", "GitHub", "Code", "Workspace", "Repos", "Development", "Developer",
        "src", "Documents/GitHub", "Library/CloudStorage", ".codex/worktrees", ".claude/worktrees", ".t3/worktrees",
    ]

    static let projectIndicators = [
        "package.json", "Cargo.toml", "go.mod", "pyproject.toml", "requirements.txt", "pom.xml", "build.gradle",
        "terragrunt.hcl", "Gemfile", "composer.json", "pubspec.yaml", "Package.swift", "Makefile", "build.zig",
        "build.zig.zon", ".git",
    ]

    /// Folders the walk never enters.
    static let skipped: Set<String> = ["Library", "Applications", "Movies", "Music", "Pictures", "Public", ".Trash"]

    /// `MIN_AGE_DAYS`: anything built more recently is shown but not ticked.
    static let minAgeDays = 7
    static let maxDepth = 6

    /// One project and its artifacts.
    static func scan(home: URL = .homeDirectory, kept: [String], now: Date = .now) -> [CareCleanFinding] {
        let roots = searchPaths.map { home.appending(path: $0, directoryHint: .isDirectory) }
            .filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }

        // Each search folder walked on its own core.
        let lock = NSLock()
        var byProject: [URL: [URL]] = [:]
        DispatchQueue.concurrentPerform(iterations: roots.count) { index in
            var found: [URL: [URL]] = [:]
            walk(roots[index], depth: 0, found: &found)
            lock.lock()
            byProject.merge(found) { $0 + $1 }
            lock.unlock()
        }
        if Task.isCancelled { return [] }

        // Source checked into git isn't output: one git call per project.
        let keptSet = Set(kept)
        var planned: [(project: URL, artifacts: [URL])] = []
        for (project, candidates) in byProject {
            let tracked = trackedNames(candidates.map(\.lastPathComponent), in: project)
            let artifacts = candidates.filter { url in
                !tracked.contains(url.lastPathComponent) && !PathClaims.isInside(StorageSafety.trimmedPath(url), keptSet)
            }
            if !artifacts.isEmpty { planned.append((project, artifacts)) }
        }

        let all = planned.flatMap(\.artifacts)
        let sizes = DiskUsage.allocated(all)
        let recent = now.addingTimeInterval(-Double(minAgeDays) * 86_400)
        var findings: [CareCleanFinding] = []
        var cursor = 0
        for (project, artifacts) in planned {
            let targets = zip(artifacts, sizes[cursor..<cursor + artifacts.count]).compactMap { url, bytes in
                bytes > 0 ? TempTarget(url: url, root: project, bytes: bytes) : nil
            }
            cursor += artifacts.count
            let total = targets.reduce(Int64(0)) { $0 + $1.bytes }
            guard total >= CareCleanScanner.minimumBytes else { continue }
            let names = targets.sorted { $0.bytes > $1.bytes }.map(\.url.lastPathComponent)
            let spot = TempSpot(
                id: "care.projects.\(StorageSafety.trimmedPath(project))",
                title: project.lastPathComponent,
                symbol: CareCleanSection.projects.symbol,
                what: "\(StorageFormat.path(project)) · \(names.joined(separator: ", "))",
                after: "Run the project's install or build again before it runs.",
                safety: .rebuilt
            )
            let built = targets.map { CareCleanScanner.modified($0.url) }.max() ?? .distantPast
            findings.append(CareCleanFinding(
                section: .projects,
                finding: TempFinding(spot: spot, targets: targets.sorted { $0.bytes > $1.bytes }),
                isRecent: built > recent
            ))
        }
        return findings.sorted { $0.bytes > $1.bytes }
    }

    private static func walk(_ folder: URL, depth: Int, found: inout [URL: [URL]]) {
        guard depth <= maxDepth, !Task.isCancelled else { return }
        let children = directories(in: folder)
        let isProject = projectIndicators.contains { FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false)) }
        for child in children {
            let name = child.lastPathComponent
            if isProject, targets.contains(name), isPurgeable(child, in: folder) {
                found[folder, default: []].append(child)
                continue
            }
            // Never walk into an artifact, a hidden folder, or a system folder.
            if targets.contains(name) || skipped.contains(name) || (name.hasPrefix(".") && depth > 0) { continue }
            walk(child, depth: depth + 1, found: &found)
        }
    }

    /// Which of `names` git tracks in `project`.
    static func trackedNames(_ names: [String], in project: URL) -> Set<String> {
        guard FileManager.default.fileExists(atPath: project.appending(path: ".git").path(percentEncoded: false)) else { return [] }
        let output = CareOptimizer.shell("/usr/bin/git", ["-C", project.path(percentEncoded: false), "ls-files", "-z", "--"] + names, timeout: 20).output
        var tracked: Set<String> = []
        for entry in output.split(separator: "\0") {
            if let first = entry.split(separator: "/").first { tracked.insert(String(first)) }
        }
        return tracked
    }

    /// The per-name guards from `is_protected_purge_artifact`.
    static func isPurgeable(_ artifact: URL, in project: URL) -> Bool {
        let name = artifact.lastPathComponent
        let fm = FileManager.default
        func exists(_ relative: String, in base: URL) -> Bool { fm.fileExists(atPath: base.appending(path: relative).path(percentEncoded: false)) }

        switch name {
        case "bin":
            // .NET only: a project file beside it, Debug or Release inside.
            let hasProjectFile = (try? fm.contentsOfDirectory(atPath: project.path(percentEncoded: false)))?
                .contains { $0.hasSuffix(".csproj") || $0.hasSuffix(".fsproj") || $0.hasSuffix(".vbproj") } ?? false
            return hasProjectFile && (exists("Debug", in: artifact) || exists("Release", in: artifact))
        case "vendor":
            // PHP Composer only. Go and Ruby vendor folders are source you chose to keep.
            return exists("composer.json", in: project) && !exists("go.mod", in: project) && exists("autoload.php", in: artifact)
        case "build", "dist", "target", "coverage", "obj":
            // Authored content: a project inside the output folder means it isn't output.
            return !projectIndicators.contains { $0 != ".git" && exists($0, in: artifact) }
        case "venv", ".venv":
            return exists("pyvenv.cfg", in: artifact)
        default:
            return true
        }
    }

    private static func directories(in folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [])) ?? []
        return children.filter { child in
            guard let values = try? child.resourceValues(forKeys: Set(keys)) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true && values.isPackage != true
        }
    }
}

enum CareInstallers {
    static let scanPaths = [
        "Downloads", "Desktop", "Documents", "Public", "Library/Downloads", "Library/Caches/Homebrew",
        "Library/Mobile Documents/com~apple~CloudDocs/Downloads",
        "Library/Containers/com.apple.mail/Data/Library/Mail Downloads",
        "Library/Application Support/Telegram Desktop", "Downloads/Telegram Desktop",
    ]
    static let types: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]
    static let maxDepth = 2

    /// One finding per folder that holds installers.
    static func scan(home: URL = .homeDirectory, kept: [String]) -> [CareCleanFinding] {
        var byFolder: [String: [TempTarget]] = [:]
        var seen: Set<String> = []
        for relative in scanPaths {
            let root = home.appending(path: relative, directoryHint: .isDirectory)
            collect(in: root, depth: 1, label: relative, seen: &seen, kept: kept, into: &byFolder)
        }
        return byFolder.compactMap { label, targets in
            let total = targets.reduce(Int64(0)) { $0 + $1.bytes }
            guard total >= CareCleanScanner.minimumBytes else { return nil }
            let spot = TempSpot(
                id: "care.installers.\(label)", title: "Installers in \(label.split(separator: "/").last.map(String.init) ?? label)",
                symbol: CareCleanSection.installers.symbol,
                what: "\(targets.count) disk image\(targets.count == 1 ? "" : "s"), package\(targets.count == 1 ? "" : "s") or installer zip\(targets.count == 1 ? "" : "s") in ~/\(label).",
                after: "Apps you installed from them keep working. You'd download one again to reinstall.",
                safety: .checkFirst
            )
            return CareCleanFinding(section: .installers, finding: TempFinding(spot: spot, targets: targets.sorted { $0.bytes > $1.bytes }))
        }
        .sorted { $0.bytes > $1.bytes }
    }

    private static func collect(in folder: URL, depth: Int, label: String, seen: inout Set<String>, kept: [String], into result: inout [String: [TempTarget]]) {
        guard depth <= maxDepth else { return }
        for child in TempDataScanner.children(of: folder) {
            guard let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]), values.isSymbolicLink != true else { continue }
            let path = StorageSafety.trimmedPath(child)
            if values.isDirectory == true, values.isPackage != true {
                collect(in: child, depth: depth + 1, label: label, seen: &seen, kept: kept, into: &result)
                continue
            }
            let ext = child.pathExtension.lowercased()
            guard types.contains(ext) || (ext == "zip" && isInstallerZip(child)) else { continue }
            guard seen.insert(path).inserted, !kept.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else { continue }
            let bytes = DiskUsage.allocated(child, isCancelled: { false })
            if bytes > 0 { result[label, default: []].append(TempTarget(url: child, root: child.deletingLastPathComponent(), bytes: bytes)) }
        }
    }

    /// A zip whose top two levels hold an app, a package or a disk image.
    static func isInstallerZip(_ url: URL) -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/zipinfo")
        process.arguments = ["-1", url.path(percentEncoded: false)]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return false }
        let entries = String(decoding: data, as: UTF8.self).split(separator: "\n")
        return entries.contains { entry in
            let parts = entry.split(separator: "/")
            guard let first = parts.prefix(2).first(where: { $0.hasSuffix(".app") || $0.hasSuffix(".pkg") || $0.hasSuffix(".dmg") || $0.hasSuffix(".mpkg") }) else { return false }
            return !first.isEmpty
        }
    }
}
