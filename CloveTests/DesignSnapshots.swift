import SwiftUI
import Testing
@testable import Clove

/// Opt in by creating build/Design in the checkout.
@MainActor
struct DesignSnapshots {
    private let directory = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "build/Design")

    @Test func activity() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let names = ["Xcode", "Safari", "Terminal", "Finder", "Messages", "Preview", "Mail", "Notes", "Music"]
        let groups = names.enumerated().map { index, name in
            let path = switch name {
            case "Safari", "Xcode": "/Applications/\(name).app"
            case "Terminal": "/System/Applications/Utilities/Terminal.app"
            case "Finder": "/System/Library/CoreServices/Finder.app"
            default: "/System/Applications/\(name).app"
            }
            return AppActivity(id: name, kind: .app(bundlePath: path, bundleID: nil), name: name,
                               rootPID: Int32(index), cpu: 160 / Double(index + 1), memoryBytes: 4_000_000_000 / Int64(index + 1),
                               members: [], processCount: index == 1 ? 14 : 1, isClove: false)
        }
        for (title, width) in [("Activity", 800.0), ("Activity-narrow", 440)] {
            try render(title, width: width) {
                PageHeader(title: "Activity")
                SystemCharts(history: Self.history, readings: [.processor, .memory])
                ActivitySection(groups: groups, running: RunningStore())
                Card(title: "Dev servers", note: "1") {
                    RunningRow(process: RunningProcess(pid: 1, kind: .devServer, name: "Vite",
                        startedBy: nil, command: "", startedAt: .now, memoryBytes: 231_000_000,
                        ports: [5173], folder: URL(filePath: "/Projects/Clove")), isStopping: false)
                        .cardRow()
                }
            }
        }
    }

    @Test func health() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        for (title, width) in [("Health", 800.0), ("Health-narrow", 440)] {
            try render(title, width: width) {
                HealthOverview(history: Self.history) {}
            }
        }
    }

    /// Three minutes of a Mac doing a build halfway through.
    private static let history = (0..<CareHealthSnapshot.historyCapacity).map { index in
        let x = Double(index)
        let burst = exp(-pow((x - 55) / 12, 2))
        var s = CareHealthSnapshot()
        s.cpuUsage = 18 + 9 * sin(x / 5) + 4 * sin(x * 1.7) + 58 * burst
        let load = s.cpuUsage
        s.cores = (0..<10).map { min(100, max(2, load + 40 * sin(Double($0) * 2.1))) }
        s.cpuCores = 10
        s.load = (3.2, 2.9, 2.4)
        s.memoryTotal = 17_179_869_184
        s.memoryApps = 7_400_000_000 + Int64(1_500_000_000 * burst)
        s.memoryWired = 2_600_000_000
        s.memoryCompressed = 2_100_000_000
        s.memoryUsed = s.memoryApps + s.memoryWired + s.memoryCompressed
        s.swapUsed = 1_200_000_000
        s.diskTotal = 494_000_000_000
        s.diskFree = 38_000_000_000
        s.diskUsed = 456_000_000_000
        s.diskRead = 3 + 60 * burst
        s.diskWrite = 1 + 30 * abs(sin(x / 9))
        s.networkIn = 400_000 + 900_000 * abs(sin(x / 11))
        s.networkOut = 82_000 + 60_000 * abs(cos(x / 6))
        s.battery = .init(percent: 81, isCharging: true, cycles: 212, health: 91)
        s.uptime = 400_000
        s.hardware = .init(model: "", chip: "Apple M4", memory: 16_000_000_000, os: "macOS 27.3")
        return s
    }

    private struct Folder: Identifiable {
        let id: String
        let bytes: Double
    }

    @Test func charts() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let folders = zip(["Developer", "Library", "Movies", "Pictures", "Downloads", "Documents", "Music", "Desktop", ".cache", ".npm", "go", "Public"],
                          [182.0, 96, 61, 44, 23, 18, 9, 7, 6, 4, 2, 0.4]).map { Folder(id: $0, bytes: $1) }
        try render("Charts") {
            Card { Treemap(items: folders, size: \.bytes, name: \.id, detail: { StorageFormat.gb($0.bytes) }) { _ in }.frame(height: 260).padding(15) }
            Card { SkeletonRows() }
            HStack { Loader(size: 12); Loader(); Loader(size: 24); LoadingState(title: "Finding your apps…").frame(height: 90) }
        }
    }

    @Test func treemapFillsItsBoundsBySize() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 200)
        let frames = Treemap<Folder>.frames([6, 6, 4, 3, 2, 2, 1], in: bounds)
        #expect(frames.count == 7)
        #expect(abs(frames.reduce(0) { $0 + $1.width * $1.height } - 80_000) < 0.01)
        #expect(abs(frames[0].width * frames[0].height - 20_000) < 0.01)
        #expect(frames.allSatisfy { bounds.insetBy(dx: -0.01, dy: -0.01).contains($0) })
        for (a, b) in zip(frames, frames.dropFirst()) { #expect(!a.insetBy(dx: 0.01, dy: 0.01).intersects(b)) }
        #expect(Treemap<Folder>.frames([0, 0], in: bounds) == [.zero, .zero])
    }

    @Test func trendLineStaysInsideItsReadings() {
        let size = CGSize(width: 190, height: 102)
        let box = TrendLine.path([20, 80, 80, 5, 60, 61, 30], top: 100, capacity: 20, size: size).boundingBoxOfPath
        #expect(abs(box.minY - TrendLine.y(80, top: 100, height: 102)) < 0.01)
        #expect(abs(box.maxY - TrendLine.y(5, top: 100, height: 102)) < 0.01)
        #expect(abs(box.maxX - 190) < 0.01 && abs(box.width - 60) < 0.01)
        #expect(TrendLine.path([], top: 100, capacity: 20, size: size).isEmpty)
    }

    @Test func chartScalesToCleanNumbers() {
        #expect([0, 0.7, 1, 13, 480, 2_100_000].map(TrendChart.niceCeiling) == [1, 1, 1, 20, 500, 5_000_000])
        #expect([4, 60, 128, 180].map(TrendChart.ago) == ["4s ago", "1m ago", "2m 8s ago", "3m ago"])
    }

    /// Two real looks at this Mac: every core is read, and memory's parts add up.
    @Test func samplerReadsCoresAndMemoryParts() async throws {
        let sampler = CareHealthSampler()
        _ = sampler.sample()
        try await Task.sleep(for: .milliseconds(300))
        let s = sampler.sample()
        #expect(s.cores.count == s.cpuCores)
        #expect(s.cores.allSatisfy { (0...100).contains($0) })
        #expect(s.memoryApps + s.memoryWired + s.memoryCompressed == s.memoryUsed)
        #expect(s.memoryUsed > 0 && s.memoryUsed <= s.memoryTotal)
    }

    #if DEBUG
    @Test func storage() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let gb: Int64 = 1_000_000_000
        let sizes: [Int64] = [65, 128, 52, 32, 24, 9, 87, 12, 3]
        var reports: [StorageKind: StorageKindReport] = [:]
        for (kind, size) in zip(StorageKind.allCases, sizes) {
            reports[kind] = StorageKindReport(bytes: size * gb)
        }
        for (kind, path, size) in [(StorageKind.apps, "/Applications/Xcode.app", 23),
                                   (.developer, "/Projects/Clove", 16), (.movies, "/Movies/Exports", 11),
                                   (.caches, "/Library/Caches/Builds", 6), (.documents, "/Documents/Design", 3)] {
            reports[kind]?.items = [StorageItem(url: URL(filePath: path, directoryHint: .isDirectory), kind: kind, bytes: Int64(size) * gb)]
        }
        let target = TempTarget(url: URL(filePath: "/Sample/DerivedData"), root: URL(filePath: "/Sample"), bytes: 8 * gb)
        let volume = StorageVolume(capacity: 512 * gb, available: (512 - sizes.reduce(0, +)) * gb)
        let store = StorageStore(previewVolume: volume, reports: reports,
                                 findings: [TempFinding(spot: TempDataScanner.derivedData, targets: [target])])
        try render("Storage") { StorageOverview(storage: store) }
        try render("Storage-narrow", width: 480) { StorageOverview(storage: store) }
        store.pinned = .developer
        try render("Storage-category") { StorageOverview(storage: store) }
    }
    #endif

    private func render(_ title: String, width: CGFloat = 800, @ViewBuilder content: () -> some View) throws {
        for dark in [false, true] {
            let page = VStack(alignment: .leading, spacing: Metrics.sectionSpacing) { content() }
                .pageColumn()
                .frame(width: width).fixedSize(horizontal: false, vertical: true)
                .background(Palette.background)
                .environment(\.colorScheme, dark ? .dark : .light)
            let host = NSHostingView(rootView: page)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            window.setContentSize(host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            try png.write(to: directory.appending(path: "\(title)-\(dark ? "dark" : "light").png"))
        }
    }
}
