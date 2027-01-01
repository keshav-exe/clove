#if DEBUG
import SwiftUI
import Testing
@testable import Clove

/// Every notch tab in every state, on the island's real shape. Renders to
/// CLOVE_SNAPSHOT_DIR when it's set, and does nothing otherwise.
@MainActor
struct PanelSnapshots {
    private nonisolated static let directory = ProcessInfo.processInfo.environment["CLOVE_SNAPSHOT_DIR"]

    @Test(.enabled(if: directory != nil))
    func skills() async throws {
        let model = PageSnapshots.model()
        model.ensureSelectionVisible()
        try await render("skills", .skills, model) { SkillsPanel() }
        model.togglePinGroup("Shipping")
        model.toggleTagFilter("Design")
        try await render("skills-group", .skills, model) { SkillsPanel() }
        model.clearTagFilter()
        model.query = "kubernetes"
        try await render("skills-no-match", .skills, model) { SkillsPanel() }
        model.query = ""
        model.skills = []
        try await render("skills-empty", .skills, model) { SkillsPanel() }
    }

    @Test(.enabled(if: directory != nil))
    func storage() async throws {
        let gb: Int64 = 1_000_000_000
        let sizes: [Int64] = [65, 128, 52, 32, 24, 9, 87, 12, 3]
        let reports = Dictionary(uniqueKeysWithValues: zip(StorageKind.allCases, sizes).map { ($0, StorageKindReport(bytes: $1 * gb)) })
        let target = TempTarget(url: URL(filePath: "/Sample/DerivedData"), root: URL(filePath: "/Sample"), bytes: 8 * gb)
        let volume = StorageVolume(capacity: 512 * gb, available: (512 - sizes.reduce(0, +)) * gb)
        for (name, findings) in [("storage", [TempFinding(spot: TempDataScanner.derivedData, targets: [target])]), ("storage-clear", [])] {
            var reports = reports
            if name == "storage" {
                reports[.caches]?.items = [StorageItem(url: URL(filePath: "/Library/Caches/Builds", directoryHint: .isDirectory), kind: .caches, bytes: 12 * gb)]
            }
            let store = StorageStore(previewVolume: volume, reports: reports, findings: findings)
            try await render(name, .storage, PageSnapshots.model(), fits: true) { StoragePanel(store: store) { _ in } openKind: { _ in } }
        }
    }

    @Test(.enabled(if: directory != nil))
    func trending() async throws {
        let model = PageSnapshots.model()
        let skills = [("vercel-labs/skills", "find-skills", 1_240_000), ("anthropics/skills", "frontend-design", 402_300),
                      ("remotion-dev/skills", "remotion-best-practices", 180_400), ("a-very-long-organisation-name/skills", "a-skill-whose-name-runs-long", 9_800),
                      ("a/b", "seo-audit", 7_100), ("a/b", "typography", 4_300), ("a/b", "animations", 990), ("a/b", "forms", 12)]
            .map { MarketplaceSkill(source: $0.0, skillId: $0.1, name: $0.1, installs: $0.2, weeklyInstalls: [3, 5, 4, 8, 9, 12]) }
        try await render("trending", .trending, model) { TrendingList(feed: .loaded(skills)) {} }
        try await render("trending-offline", .trending, model) { TrendingList(feed: .failed("Check your connection and try again.")) {} }
    }

    private func render<Content: View>(_ name: String, _ tab: PanelBlock, _ model: AppModel, fits: Bool = false, @ViewBuilder content: () -> Content) async throws {
        let directory = try #require(Self.directory)
        model.settings.shotputTab = false
        model.settings.accessMode = .notch
        model.settings.panelBlocks = [.now, .skills, .storage, .trending]
        model.settings.panelBlock = tab
        let shape = NotchShape(topRadius: 10, bottomRadius: 26)
        let board = VStack(spacing: 0) {
            PanelTabStrip(gap: 190).frame(height: 32)
            content().frame(height: fits ? nil : NotchModel.contentHeight)
        }
        .frame(width: NotchModel.panelWidth)
        .padding(.horizontal, 10)
        .background {
            LiquidGlass(shape: shape, tint: 0, camera: CGSize(width: 190, height: 32))
                .overlay(alignment: .bottom) { IslandGlow(colors: LiveIslandGlow.resting, isCard: false) }
        }
        .clipShape(shape)
        .overlay(alignment: .top) { NotchShape(topRadius: 5, bottomRadius: 10).fill(.black).frame(width: 200, height: 32) }
        .padding([.horizontal, .bottom], 24)
        .background(Color(white: 0.35))
        .environment(model)
        .environment(\.colorScheme, .dark)
        .environment(\.controlActiveState, .key)
        let host = NSHostingView(rootView: board)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(350))
        host.layoutSubtreeIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        try #require(image.representation(using: .png, properties: [:])).write(to: URL(filePath: directory).appending(path: "panel-\(name).png"))
        window.close()
    }
}
#endif
