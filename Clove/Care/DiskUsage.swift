import Darwin
import Foundation
import Synchronization

/// What a file or folder takes on disk, measured the way `du` does: blocks
/// actually allocated, hard links counted once, links never followed, one
/// volume only. Walks with `fts`, which reads each entry's stat in the same
/// pass, several times faster than asking Foundation for resource values.
enum DiskUsage {
    static func allocated(_ url: URL, isCancelled: () -> Bool = { Task.isCancelled }) -> Int64 {
        allocated(path: url.path(percentEncoded: false), isCancelled: isCancelled)
    }

    static func allocated(path: String, isCancelled: () -> Bool = { Task.isCancelled }) -> Int64 {
        guard let root = strdup(path) else { return 0 }
        defer { free(root) }
        var argv: [UnsafeMutablePointer<CChar>?] = [root, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return 0 }
        defer { fts_close(fts) }

        var total: Int64 = 0
        var linked: Set<UInt64> = []
        var visited = 0
        while let entry = fts_read(fts) {
            visited += 1
            if visited & 0xFFF == 0, isCancelled() { break }
            let info = Int32(entry.pointee.fts_info)
            // FTS_DP is a folder's second visit, after its contents: counted once on the way in.
            guard info != FTS_DP, info != FTS_DNR, info != FTS_ERR, info != FTS_NS, let stat = entry.pointee.fts_statp else { continue }
            if stat.pointee.st_nlink > 1, info != FTS_D {
                let key = UInt64(UInt32(bitPattern: stat.pointee.st_dev)) << 32 ^ UInt64(stat.pointee.st_ino)
                guard linked.insert(key).inserted else { continue }
            }
            total += Int64(stat.pointee.st_blocks) * 512
        }
        return total
    }

    /// Folders measured at once. A third of the cores: a walk that takes them
    /// all makes the whole Mac stutter, Clove included.
    static let parallelWalks = max(2, ProcessInfo.processInfo.activeProcessorCount / 3)

    /// Sizes many paths, a few at once, in the order given.
    static func allocated(_ urls: [URL]) -> [Int64] {
        guard !urls.isEmpty else { return [] }
        let sizes = UnsafeMutableBufferPointer<Int64>.allocate(capacity: urls.count)
        sizes.initialize(repeating: 0)
        defer { sizes.deallocate() }
        let box = SendableBuffer(sizes)
        let next = Mutex(0)
        DispatchQueue.concurrentPerform(iterations: min(parallelWalks, urls.count)) { _ in
            while true {
                let index = next.withLock { value in
                    defer { value += 1 }
                    return value
                }
                guard index < urls.count else { return }
                box.buffer[index] = allocated(urls[index], isCancelled: { false })
            }
        }
        return Array(sizes)
    }
}

/// Lets `concurrentPerform` write each result to its own slot.
private struct SendableBuffer: @unchecked Sendable {
    let buffer: UnsafeMutableBufferPointer<Int64>
    init(_ buffer: UnsafeMutableBufferPointer<Int64>) { self.buffer = buffer }
}
