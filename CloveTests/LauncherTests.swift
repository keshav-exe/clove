import AppKit
import SwiftUI
import Testing
@testable import Clove

@MainActor
struct LauncherTests {
    private func makeModel() -> AppModel {
        AppModel(
            settings: SettingsStore(defaults: UserDefaults(suiteName: "LauncherTests.\(UUID().uuidString)")!),
            persistence: TagPersistence(fileURL: URL.temporaryDirectory.appending(path: "clove-launcher-\(UUID().uuidString).json"))
        )
    }

    private func makeLauncher(_ model: AppModel? = nil) -> LauncherModel {
        let model = model ?? makeModel()
        model.didScan = true
        model.skills = AppModel.preview.skills
        let launcher = LauncherModel(model: model)
        launcher.prepare()
        return launcher
    }

    @Test func opensAsJustABar() {
        let launcher = makeLauncher()
        #expect(launcher.results.isEmpty)
        #expect(!launcher.foundNothing)
        launcher.query = "zzzzqq"
        #expect(launcher.foundNothing)
    }

    @Test(arguments: [("stor", "Storage"), ("empty", "Empty Trash"), ("trash", "Empty Trash"), ("et", "Empty Trash"),
                      ("uninst", "Apps"), ("prefer", "Settings"), ("nextjs", "nextjs"), ("clear ca", "Clear Caches")])
    func findsTheObviousThing(query: String, title: String) {
        let launcher = makeLauncher()
        launcher.query = query
        #expect(launcher.results.first?.title == title)
    }

    @Test func neverMoreThanTheNumberKeysReach() {
        let launcher = makeLauncher()
        launcher.query = "e"
        #expect(launcher.results.count <= LauncherSearch.limit)
    }

    @Test func whatYouPickRises() {
        let launcher = makeLauncher()
        launcher.query = "s"
        let titles = launcher.results.map(\.title)
        #expect(titles.first != "Settings")
        for _ in 0..<3 {
            launcher.query = "settings"
            launcher.run()
        }
        launcher.query = "s"
        #expect(launcher.results.first?.title == "Settings")
    }

    @Test func movingWrapsAndTypingStartsOver() {
        let launcher = makeLauncher()
        launcher.query = "s"
        launcher.move(by: -1)
        #expect(launcher.selection == launcher.results.count - 1)
        launcher.move(by: 1)
        #expect(launcher.selection == 0)
        launcher.move(by: 1)
        launcher.query = "st"
        #expect(launcher.selection == 0)
    }

    @Test func pagesCommandsAndSkillsGoWhereTheyShould() {
        let launcher = makeLauncher()
        var closes = 0, page: SidebarItem?, command: LauncherCommand?, inserted: String?
        launcher.onClose = { closes += 1 }
        launcher.onPage = { page = $0 }
        launcher.onCommand = { command = $0 }
        launcher.onInsert = { inserted = $0 }
        launcher.query = "storage"
        launcher.run()
        #expect(page == .storage)
        launcher.query = "quit"
        launcher.run(number: 1)
        #expect(command == .quit)
        launcher.query = "swiftui-pro"
        launcher.run()
        #expect(inserted?.contains("swiftui-pro") == true)
        #expect(closes == 3)
        launcher.run(number: 9)
        #expect(closes == 3)
    }

    @Test func hiddenIconsOnlyComeUpWithTheArrowOn() {
        let launcher = makeLauncher()
        launcher.query = "hidden icons"
        #expect(!launcher.results.contains { $0.id == "command:toggleIcons" })
        launcher.iconsAreHidden = { true }
        launcher.prepare()
        launcher.query = "hidden icons"
        #expect(launcher.results.first?.title == "Show Hidden Icons")
    }

    #if DEBUG
    /// Nothing is deleted on the first Return, and moving away takes the question back.
    @Test func emptyingTheTrashAsksFirst() async throws {
        let bytes: Int64 = 2_000_000_000
        var trash = StorageKindReport(bytes: bytes)
        trash.items = [StorageItem(url: URL(filePath: "/Sample/none"), kind: .trash, bytes: bytes)]
        let store = StorageStore(previewVolume: StorageVolume(capacity: bytes * 9, available: bytes), reports: [.trash: trash], findings: [])
        let launcher = LauncherModel(model: makeModel(), storage: store)
        launcher.prepare()
        launcher.query = "empty trash"
        let item = try #require(launcher.selected)
        #expect(item.id == "care:emptyTrash")
        launcher.run()
        for _ in 0..<100 where launcher.armed == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(launcher.armed == item.id)
        #expect(launcher.detail(for: item).contains("Press Return again"))
        #expect(store.clearableBytes(for: .trash) == bytes)
        launcher.move(by: 1)
        #expect(launcher.armed == nil)
        #expect(store.clearableBytes(for: .trash) == bytes)
    }
    #endif

    @Test func menuLeadsWithYourTools() {
        let standard = ClovePage.menu(for: [])
        #expect(standard.main.map(\.title) == ["Activity", "Storage", "Clean", "Skills"])
        let chosen = ClovePage.menu(for: [.health, .trending])
        #expect(chosen.main.map(\.title) == ["Health", "Discover"])
        #expect(chosen.main.count + chosen.more.count == ClovePage.all.count)
        for shortcut in MenuBarShortcut.allCases {
            #expect(ClovePage.menu(for: [shortcut]).main.count == 1)
        }
    }

    @Test func theMenuShowsSearchToolsAndTheRestUnderMore() throws {
        let menu = CloveMenu()
        menu.searchShortcut = { .defaultSearch }
        menu.shortcuts = { [.storage] }
        menu.menuNeedsUpdate(menu.menu)
        let titles = menu.menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(titles == ["Search Clove…", "Open Panel", "Storage", "More", "Settings…", "Check for Updates…", "Quit Clove"])
        #expect(menu.menu.items[0].keyEquivalent == " ")
        #expect(try #require(menu.menu.item(withTitle: "More")?.submenu).items.count == ClovePage.all.count - 1)
        menu.iconsAreHidden = { true }
        menu.menuNeedsUpdate(menu.menu)
        #expect(menu.menu.item(withTitle: "Show Hidden Icons") != nil)
    }

    #if DEBUG
    private nonisolated static let directory = ProcessInfo.processInfo.environment["CLOVE_SNAPSHOT_DIR"]

    @Test(.enabled(if: directory != nil))
    func render() async throws {
        let directory = try #require(Self.directory)
        let launcher = LauncherModel(model: PageSnapshots.model())
        launcher.prepare()
        for (name, query) in [("bar", ""), ("results", "c"), ("none", "zzzzqq")] {
            launcher.query = query
            for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let size = CGSize(width: LauncherView.width, height: LauncherView.height(rows: launcher.results.count, isEmptyResult: launcher.foundNothing))
                let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -10_000, y: -10_000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                let host = NSHostingView(rootView: LauncherView(launcher: launcher).background(Palette.background))
                host.sizingOptions = []
                window.contentView = host
                window.setContentSize(size)
                host.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(300))
                let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: image)
                try #require(image.representation(using: .png, properties: [:])).write(to: URL(filePath: directory).appending(path: "launcher-\(name)-\(scheme).png"))
                window.close()
            }
        }
    }
    #endif
}
