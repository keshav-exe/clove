import Foundation

struct CareDiskEntry: Identifiable, Sendable, Hashable {
    let url: URL
    let bytes: Int64
    let isFolder: Bool
    let modified: Date?

    var id: URL { url }
    var name: String { url.lastPathComponent }
}

struct CareDiskListing: Sendable {
    let folder: URL
    let entries: [CareDiskEntry]
    var total: Int64 { entries.reduce(0) { $0 + $1.bytes } }
}

actor CareAnalyzer {
    private var cache: [URL: CareDiskListing] = [:]

    /// Folders skipped by default: virtual or system-managed.
    static let skipped: Set<String> = ["/System/Volumes/Data/private/var/vm", "/dev", "/Volumes", "/System/Volumes", "/private/var/vm", "/net", "/home"]

    func listing(of folder: URL, refresh: Bool = false) async -> CareDiskListing {
        let key = folder.standardizedFileURL
        if !refresh, let cached = cache[key] { return cached }
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .contentModificationDateKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        let children = (try? FileManager.default.contentsOfDirectory(at: key, includingPropertiesForKeys: keys, options: [])) ?? []

        let entries = await withTaskGroup(of: CareDiskEntry?.self) { group in
            var pending = children[...]
            func startNext() {
                guard let child = pending.popFirst() else { return }
                group.addTask(priority: .utility) {
                    guard !Task.isCancelled, !Self.skipped.contains(child.path(percentEncoded: false)) else { return nil }
                    guard let values = try? child.resourceValues(forKeys: Set(keys)) else { return nil }
                    if values.isSymbolicLink == true { return nil }
                    let isFolder = values.isDirectory == true
                    let bytes = isFolder
                        ? DiskUsage.allocated(child)
                        : Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                    return CareDiskEntry(url: child, bytes: bytes, isFolder: isFolder && values.isPackage != true, modified: values.contentModificationDate)
                }
            }
            for _ in 0..<DiskUsage.parallelWalks { startNext() }
            var found: [CareDiskEntry] = []
            for await entry in group {
                startNext()
                if let entry, entry.bytes > 0 { found.append(entry) }
            }
            return found.sorted { $0.bytes > $1.bytes }
        }
        let listing = CareDiskListing(folder: key, entries: entries)
        if !Task.isCancelled { cache[key] = listing }
        return listing
    }

    /// Forget a folder and everything above it, after something inside changed.
    func invalidate(_ url: URL) {
        let path = StorageSafety.trimmedPath(url)
        cache = cache.filter { key, _ in
            let keyPath = StorageSafety.trimmedPath(key)
            return !(path == keyPath || path.hasPrefix(keyPath + "/"))
        }
    }

    static func device(of url: URL) -> dev_t? {
        var info = stat()
        return lstat(url.path(percentEncoded: false), &info) == 0 ? info.st_dev : nil
    }
}
