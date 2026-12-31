import Foundation

/// A universal app and how much of it is Intel code.
struct CareSlimCandidate: Identifiable, Sendable, Hashable {
    let app: CareApp
    /// Bytes of x86_64 slices across every Mach-O file in the bundle.
    let intelBytes: Int64
    /// Why it can't be slimmed, if it can't.
    let skipReason: String?

    var id: URL { app.id }
}

enum CareSlim {
    /// Slimming only makes sense on Apple silicon (`sysctl hw.optional.arm64`;
    /// a Rosetta process still reads 1 here).
    static var isAppleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }

    // MARK: - Eligibility

    static func candidate(for app: CareApp, running: [RunningAppName]) -> CareSlimCandidate {
        let intel = machOFiles(in: app.url).reduce(Int64(0)) { total, file in
            total + (thinPlan(for: file)?.intelBytes ?? 0)
        }
        return CareSlimCandidate(app: app, intelBytes: intel, skipReason: skipReason(for: app, running: running))
    }

    static func skipReason(for app: CareApp, running: [RunningAppName]) -> String? {
        let fm = FileManager.default
        let path = app.url.path(percentEncoded: false)
        if (try? app.url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { return "It's a link to an app" }
        if app.isAppStore { return "App Store apps update themselves whole" }
        if app.bundleID.hasPrefix("com.apple.") { return "Apple app" }
        guard let attributes = try? fm.attributesOfItem(atPath: path),
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid()
        else { return "Not owned by you" }
        if !fm.isWritableFile(atPath: app.url.deletingLastPathComponent().path(percentEncoded: false)) { return "Its folder isn't writable" }
        if prefersRosetta(app.bundleID) { return "Set to open using Rosetta" }
        if running.contains(where: { $0.bundleID == app.bundleID }) { return "Quit it first" }
        if !isDeveloperIDSigned(app.url) { return "Not signed with a Developer ID" }
        return nil
    }

    /// `slim_app_prefers_rosetta`: Finder's "Open using Rosetta" box.
    static func prefersRosetta(_ bundleID: String) -> Bool {
        let plist = URL.homeDirectory.appending(path: "Library/Preferences/com.apple.LaunchServices/com.apple.LaunchServices.plist")
        guard let dict = NSDictionary(contentsOf: plist), let archs = dict["LSArchitecturesForX86_64"] as? [String: Any] else { return false }
        return archs[bundleID] != nil
    }

    static func isDeveloperIDSigned(_ app: URL) -> Bool {
        let info = CareOptimizer.shell("/usr/bin/codesign", ["-dv", "--verbose=2", app.path(percentEncoded: false)]).output
        guard info.contains("Authority=Developer ID Application: ") else { return false }
        let team = info.split(whereSeparator: \.isNewline).first { $0.hasPrefix("TeamIdentifier=") }?.dropFirst("TeamIdentifier=".count) ?? ""
        return team.count == 10 && team.allSatisfy { $0.isUppercase || $0.isNumber }
    }

    // MARK: - Mach-O

    /// One fat file and where its arm64 slice sits.
    struct ThinPlan: Sendable {
        let offset: UInt64
        let size: UInt64
        let intelBytes: Int64
    }

    /// Fat files holding exactly one arm64 slice plus Intel ones. Any arm64e
    /// slice leaves the file alone: macOS refuses third-party arm64e code
    /// unless its ABI is enabled, so that slice may be what actually runs.
    static func thinPlan(for file: URL) -> ThinPlan? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 8), header.count == 8 else { return nil }
        let magic = header.bigEndianUInt32(at: 0)
        let is64: Bool
        switch magic {
        case 0xCAFEBABE: is64 = false
        case 0xCAFEBABF: is64 = true
        default: return nil
        }
        let count = Int(header.bigEndianUInt32(at: 4))
        // Java class files share the magic; real fat files have a handful of slices.
        guard count > 0, count < 16 else { return nil }
        let entrySize = is64 ? 32 : 20
        guard let table = try? handle.read(upToCount: count * entrySize), table.count == count * entrySize else { return nil }

        var arm: (UInt64, UInt64)?
        var armCount = 0
        var intel: Int64 = 0
        for index in 0..<count {
            let base = index * entrySize
            let cpu = table.bigEndianUInt32(at: base)
            let subtype = table.bigEndianUInt32(at: base + 4) & 0x00FF_FFFF
            let offset = is64 ? table.bigEndianUInt64(at: base + 8) : UInt64(table.bigEndianUInt32(at: base + 8))
            let size = is64 ? table.bigEndianUInt64(at: base + 16) : UInt64(table.bigEndianUInt32(at: base + 12))
            switch cpu {
            case 0x0100_000C: // CPU_TYPE_ARM64
                if subtype == 2 { return nil } // arm64e
                armCount += 1
                arm = (offset, size)
            case 0x0100_0007, 0x0000_0007: // x86_64, i386
                intel += Int64(size)
            default:
                return nil
            }
        }
        guard armCount == 1, intel > 0, let (offset, size) = arm else { return nil }
        return ThinPlan(offset: offset, size: size, intelBytes: intel)
    }

    /// Executables, dylibs and bundles: regular files with the executable bit
    /// or a library extension, never following links.
    static func machOFiles(in app: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: app, includingPropertiesForKeys: keys, options: []) else { return [] }
        var files: [URL] = []
        for case let url as URL in walker {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true, values.isSymbolicLink != true, (values.fileSize ?? 0) > 4096 else { continue }
            let ext = url.pathExtension
            if ext.isEmpty || ext == "dylib" || ext == "so" || ext == "bundle" || ext == "node" {
                if FileManager.default.isExecutableFile(atPath: url.path(percentEncoded: false)) || !ext.isEmpty { files.append(url) }
            }
        }
        return files
    }

    // MARK: - Slimming

    enum Failure: Error, LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let text) = self { text } else { nil } }
    }

    /// Clones the app beside itself, thins the clone, checks its signature,
    /// and only then puts it in the original's place. The original goes to
    /// the Trash, so it can come back. Returns the bytes saved.
    static func slim(_ app: CareApp, running: () -> [RunningAppName]) throws -> (saved: Int64, trashed: URL?) {
        let fm = FileManager.default
        let original = app.url
        let folder = original.deletingLastPathComponent()
        let work = folder.appending(path: ".clove-slim-\(UUID().uuidString)", directoryHint: .isDirectory)
        let copy = work.appending(path: original.lastPathComponent, directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: work) }

        // A signature that's already broken can't prove the copy is intact.
        guard verify(original) else { throw Failure.message("Its signature doesn't verify as it is, so Clove can't check a slimmed copy.") }

        try fm.createDirectory(at: work, withIntermediateDirectories: false)
        guard CareOptimizer.shell("/usr/bin/ditto", ["--clone", original.path(percentEncoded: false), copy.path(percentEncoded: false)], timeout: 600).status == 0 else {
            throw Failure.message("Couldn't copy the app.")
        }

        var thinned = 0
        for file in machOFiles(in: copy) {
            guard let plan = thinPlan(for: file) else { continue }
            try thin(file, plan: plan)
            thinned += 1
        }
        guard thinned > 0 else { throw Failure.message("There's no Intel code to remove.") }

        // Finder's extended attributes fail --strict but sit outside the seal.
        _ = CareOptimizer.shell("/usr/bin/xattr", ["-cr", copy.path(percentEncoded: false)])
        guard verify(copy) else { throw Failure.message("The slimmed copy didn't pass macOS's signature check, so the original is untouched.") }
        guard !running().contains(where: { $0.bundleID == app.bundleID }) else { throw Failure.message("It opened while Clove was working. Quit it and try again.") }

        let before = TempDataScanner.allocatedSize(of: original)
        var trashed: NSURL?
        try fm.trashItem(at: original, resultingItemURL: &trashed)
        do {
            try fm.moveItem(at: copy, to: original)
        } catch {
            // Put the original back rather than leave nothing in its place.
            if let trashed = trashed as URL? { try? fm.moveItem(at: trashed, to: original) }
            throw Failure.message("Couldn't put the slimmed app in place. The original is back.")
        }
        return (max(0, before - TempDataScanner.allocatedSize(of: original)), trashed as URL?)
    }

    static func verify(_ app: URL) -> Bool {
        CareOptimizer.shell("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path(percentEncoded: false)], timeout: 300).status == 0
    }

    /// Replaces a fat file with its arm64 slice, keeping its permissions.
    static func thin(_ file: URL, plan: ThinPlan) throws {
        let handle = try FileHandle(forReadingFrom: file)
        try handle.seek(toOffset: plan.offset)
        guard let slice = try handle.read(upToCount: Int(plan.size)), slice.count == Int(plan.size) else {
            try? handle.close()
            throw Failure.message("Couldn't read \(file.lastPathComponent).")
        }
        try handle.close()
        let permissions = (try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false)))?[.posixPermissions]
        try slice.write(to: file, options: .atomic)
        if let permissions { try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path(percentEncoded: false)) }
    }
}

private extension Data {
    func bigEndianUInt32(at offset: Int) -> UInt32 {
        self[startIndex + offset..<startIndex + offset + 4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    func bigEndianUInt64(at offset: Int) -> UInt64 {
        self[startIndex + offset..<startIndex + offset + 8].reduce(0) { $0 << 8 | UInt64($1) }
    }
}
