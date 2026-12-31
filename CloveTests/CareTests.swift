import Foundation
import Testing
@testable import Clove

/// Clean, purge, uninstall, slim and health logic.
/// The cleaners delete for real, so most of these pin down what they must not reach.
final class CareTests {
    private let fm = FileManager.default
    private let home: URL

    init() throws {
        home = fm.temporaryDirectory.appending(path: "clove-care-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)
    }

    deinit {
        try? fm.removeItem(at: home)
    }

    private func write(_ relative: String, bytes: Int = 2_000_000) throws {
        let url = home.appending(path: relative)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: url)
    }

    // MARK: - Protection

    @Test func protectsFoldersToolsDependOn() {
        #expect(CareProtection.isProtected(home.appending(path: "Library/Caches/com.apple.FontRegistry"), home: home))
        #expect(CareProtection.isProtected(home.appending(path: "Library/Caches/JetBrains/IntelliJ/index"), home: home))
        #expect(CareProtection.isProtected(home.appending(path: ".ollama/models/blobs"), home: home))
        #expect(CareProtection.isProtected(home.appending(path: "Library/Caches/pnpm/dlx-123"), home: home))
        #expect(CareProtection.isProtected(URL(filePath: "/x/Chrome/Default/Local Extension Settings/abc")))
    }

    @Test func sharedRootsAreKeptButTheirContentsAreNot() {
        #expect(CareProtection.isProtected(home.appending(path: ".cache"), home: home))
        #expect(CareProtection.isProtected(home.appending(path: ".config"), home: home))
        #expect(!CareProtection.isProtected(home.appending(path: ".cache/pip"), home: home))
        #expect(!CareProtection.isProtected(home.appending(path: "Library/Caches/com.example.app"), home: home))
    }

    // MARK: - Clean scan

    @Test func namedRuleClaimsBeforeTheSweep() throws {
        try write("Library/Caches/com.apple.Safari/blob")
        try write("Library/Caches/com.example.app/blob")
        let findings = CareCleanScanner.scan(home: home, running: [], kept: [])
        let safari = findings.first { $0.title == "Safari cache" }
        let sweep = findings.first { $0.title == "User app cache" }
        #expect(safari?.finding.targets.count == 1)
        let swept = sweep?.finding.targets.map { $0.url.lastPathComponent } ?? []
        #expect(swept == ["com.example.app"])
    }

    @Test func skipsKeptAndProtectedPaths() throws {
        try write("Library/Caches/com.apple.FontRegistry/blob")
        try write("Library/Caches/com.kept.app/blob")
        let kept = [StorageSafety.trimmedPath(home.appending(path: "Library/Caches/com.kept.app"))]
        let all = CareCleanScanner.scan(home: home, running: [], kept: kept).flatMap(\.finding.targets).map(\.url.lastPathComponent)
        #expect(!all.contains("com.apple.FontRegistry"))
        #expect(!all.contains("com.kept.app"))
    }

    @Test func marksFilesAnOpenAppHolds() throws {
        try write("Library/Caches/com.example.chat/blob")
        let findings = CareCleanScanner.scan(home: home, running: [RunningAppName(bundleID: "com.example.chat", name: "Chat")], kept: [])
        let sweep = findings.first { $0.title == "User app cache" }
        #expect(sweep?.inUseBy == "Chat")
        #expect(sweep?.isSelectedByDefault == false)
    }

    @Test func globSkipsDotfilesLikeBash() throws {
        try write("Library/Logs/visible.log", bytes: 10)
        try write("Library/Logs/.hidden.log", bytes: 10)
        let names = CareCleanScanner.expand(home.path(percentEncoded: false) + "/Library/Logs/*").map { URL(filePath: $0).lastPathComponent }
        #expect(names == ["visible.log"])
    }

    @Test func catalogKeepsEveryRuleInsideHome() {
        for rule in CareCleanRule.all {
            for path in rule.paths {
                #expect(!path.hasPrefix("/"), "\(rule.label) reaches outside home")
                #expect(!path.contains(".."), "\(rule.label) climbs out of its folder")
                #expect(path != "*" && path != "Library/*", "\(rule.label) is too broad")
            }
        }
    }

    // MARK: - Purge

    @Test func purgeFindsArtifactsOnlyBesideAProject() throws {
        try write("Developer/app/package.json", bytes: 10)
        try write("Developer/app/node_modules/left-pad/index.js")
        try write("Developer/notes/node_modules/x.js")
        let findings = CarePurge.scan(home: home, kept: [])
        let projects = findings.map(\.title)
        #expect(projects == ["app"])
    }

    @Test func purgeGuardsBinVendorAndVenv() throws {
        try write("Developer/web/package.json", bytes: 10)
        try write("Developer/web/bin/cli.js", bytes: 10)
        let web = home.appending(path: "Developer/web")
        #expect(!CarePurge.isPurgeable(web.appending(path: "bin"), in: web))

        try write("Developer/dotnet/App.csproj", bytes: 10)
        try write("Developer/dotnet/bin/Debug/App.dll", bytes: 10)
        let dotnet = home.appending(path: "Developer/dotnet")
        #expect(CarePurge.isPurgeable(dotnet.appending(path: "bin"), in: dotnet))

        try write("Developer/go/go.mod", bytes: 10)
        try write("Developer/go/vendor/mod.go", bytes: 10)
        let go = home.appending(path: "Developer/go")
        #expect(!CarePurge.isPurgeable(go.appending(path: "vendor"), in: go))

        try write("Developer/py/pyproject.toml", bytes: 10)
        try write("Developer/py/venv/notes.txt", bytes: 10)
        let py = home.appending(path: "Developer/py")
        #expect(!CarePurge.isPurgeable(py.appending(path: "venv"), in: py))
        try write("Developer/py/venv/pyvenv.cfg", bytes: 10)
        #expect(CarePurge.isPurgeable(py.appending(path: "venv"), in: py))
    }

    @Test func buildFolderHoldingAProjectIsNotOutput() throws {
        try write("Developer/mono/package.json", bytes: 10)
        try write("Developer/mono/build/package.json", bytes: 10)
        let mono = home.appending(path: "Developer/mono")
        #expect(!CarePurge.isPurgeable(mono.appending(path: "build"), in: mono))
    }

    // MARK: - Uninstall

    @Test func nameVariantsDropChannelSuffixes() {
        #expect(CareApps.nameVariants("Zed Nightly").contains("Zed"))
        #expect(CareApps.nameVariants("Visual Studio Code").contains("VisualStudioCode"))
        #expect(CareApps.nameVariants("Visual Studio Code").contains("Visual-Studio-Code"))
    }

    @Test func commonNamesNeverBecomeLeftoverPaths() {
        let app = CareApp(url: URL(filePath: "/Applications/Helper.app"), name: "Helper", bundleID: "com.example.helper", bytes: 0, lastUsed: nil, isAppStore: false)
        let paths = CareApps.userPatterns(for: app, home: "/Users/me")
        #expect(!paths.contains("/Users/me/Library/Application Support/Helper"))
        #expect(paths.contains("/Users/me/Library/Application Support/com.example.helper"))
    }

    @Test func broadRootsAreNeverOffered() {
        #expect(CareApps.isBroadRoot("/Users/me/Library/Caches", home: "/Users/me"))
        #expect(CareApps.isBroadRoot("/Library/Application Support", home: "/Users/me"))
        #expect(!CareApps.isBroadRoot("/Users/me/Library/Caches/com.example", home: "/Users/me"))
    }

    // MARK: - Slim

    private func fatFile(_ slices: [(cpu: UInt32, subtype: UInt32, size: UInt32)]) throws -> URL {
        var data = Data()
        func be(_ value: UInt32) { withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) } }
        be(0xCAFEBABE)
        be(UInt32(slices.count))
        var offset: UInt32 = 4096
        for slice in slices {
            be(slice.cpu); be(slice.subtype); be(offset); be(slice.size); be(12)
            offset += slice.size
        }
        data.append(Data(repeating: 0, count: Int(4096) - data.count))
        for (index, slice) in slices.enumerated() { data.append(Data(repeating: UInt8(index + 1), count: Int(slice.size))) }
        let url = home.appending(path: "fat-\(UUID().uuidString)")
        try data.write(to: url)
        return url
    }

    @Test func thinsOnlyPlainArm64PlusIntel() throws {
        let universal = try fatFile([(0x0100_0007, 3, 100), (0x0100_000C, 0, 200)])
        let plan = try #require(CareSlim.thinPlan(for: universal))
        #expect(plan.offset == 4196)
        #expect(plan.size == 200)
        #expect(plan.intelBytes == 100)

        try CareSlim.thin(universal, plan: plan)
        let thinned = try Data(contentsOf: universal)
        #expect(thinned.count == 200)
        #expect(thinned.allSatisfy { $0 == 2 })

        let arm64e = try fatFile([(0x0100_0007, 3, 100), (0x0100_000C, 2, 200)])
        #expect(CareSlim.thinPlan(for: arm64e) == nil)

        let armOnly = try fatFile([(0x0100_000C, 0, 200)])
        #expect(CareSlim.thinPlan(for: armOnly) == nil)
    }

    // MARK: - Health

    @Test func healthScoreFollowsItsWeights() {
        var s = CareHealthSnapshot()
        s.memoryTotal = 100
        s.diskTotal = 100
        s.diskFree = 500_000_000_000
        #expect(CareHealthScore.calculate(s).score == 100)

        s.cpuUsage = 100
        // 30 × (100 − 50) / 50.
        #expect(CareHealthScore.calculate(s).score == 70)
        #expect(CareHealthScore.calculate(s).issues.contains("High CPU"))

        s.cpuUsage = 0
        s.uptime = 15 * 86_400
        #expect(CareHealthScore.calculate(s).score == 97)
        #expect(CareHealthScore.calculate(s).label == "Excellent")
    }

    @Test func batteryHealthBands() {
        #expect(CareHealthScore.batteryHealth(cycles: 100, capacity: 95).severity == .ok)
        #expect(CareHealthScore.batteryHealth(cycles: 1200, capacity: 95).severity == .warn)
        #expect(CareHealthScore.batteryHealth(cycles: 100, capacity: 55).severity == .danger)
    }
}

/// The live readers run against this Mac: they must return, not crash.
struct CareLiveTests {
    @Test func samplerReadsThisMac() async throws {
        let sampler = CareHealthSampler()
        _ = sampler.sample()
        try await Task.sleep(for: .milliseconds(300))
        let s = sampler.sample()
        #expect(s.memoryTotal > 0)
        #expect(s.diskTotal > 0)
        #expect((0...100).contains(s.cpuUsage))
        #expect(s.uptime > 0)
    }

    @Test func listsAppsAndExploresHome() async {
        _ = CareApps.installed()
        let listing = await CareAnalyzer().listing(of: .homeDirectory.appending(path: "Library/Preferences"))
        #expect(!listing.entries.isEmpty)
    }
}
