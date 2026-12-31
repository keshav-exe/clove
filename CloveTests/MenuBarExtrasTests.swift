import AppKit
import SwiftUI
import Testing
@testable import Clove

struct MenuBarHidingTests {
    private let laptop = MenuBarHiding.Screen(width: 1512, iconRoom: 663)
    private let external = MenuBarHiding.Screen(width: 1920, iconRoom: 1920)

    /// Measured on macOS 27: at 1512 points wide, 740 hides and 750 is dropped.
    @Test func anItemStaysUnderHalfTheNarrowestScreen() {
        #expect(MenuBarHiding.collapsedLength(for: [laptop]) <= 740)
        #expect(MenuBarHiding.collapsedLength(for: [laptop]) > 700)
        #expect(MenuBarHiding.collapsedLength(for: [laptop, external]) == MenuBarHiding.collapsedLength(for: [laptop]))
        #expect(MenuBarHiding.collapsedLength(for: []) > 0)
    }

    @Test func spacersOnlyWhereOneItemCannotFillTheBar() {
        #expect(MenuBarHiding.spacerCount(for: [laptop]) == 0)
        #expect(MenuBarHiding.spacerCount(for: [laptop, external]) == 2)
        #expect(MenuBarHiding.spacerCount(for: [.init(width: 5120, iconRoom: 5120), laptop]) == MenuBarHiding.maxSpacers)
        #expect(MenuBarHiding.spacerCount(for: []) == 0)
    }

    @Test func neverCollapsesOverTheArrow() {
        #expect(MenuBarHiding.canCollapse(arrow: 1100, separator: 1070))
        #expect(!MenuBarHiding.canCollapse(arrow: 1070, separator: 1100))
        #expect(!MenuBarHiding.canCollapse(arrow: 1070, separator: 1070))
        #expect(!MenuBarHiding.canCollapse(arrow: nil, separator: 1070))
        #expect(!MenuBarHiding.canCollapse(arrow: 1100, separator: nil))
    }

    @Test func jobsFollowWhereItemsLanded() {
        #expect(MenuBarHiding.leftToRight([1070, 1054, 1100]) == [1, 0, 2])
        #expect(MenuBarHiding.leftToRight([1070, nil]) == nil)
        #expect(MenuBarHiding.leftToRight([1070, 1070]) == nil)
        #expect(MenuBarHiding.leftToRight([]) == [])
    }

    @Test func aSpacerCountsOnlyBetweenTheDividerAndTheArrow() {
        #expect(MenuBarHiding.isUsable(spacer: 1080, arrow: 1100, separator: 1060))
        #expect(!MenuBarHiding.isUsable(spacer: 1040, arrow: 1100, separator: 1060))
        #expect(!MenuBarHiding.isUsable(spacer: 1120, arrow: 1100, separator: 1060))
        #expect(!MenuBarHiding.isUsable(spacer: nil, arrow: 1100, separator: 1060))
    }

    @Test func peekingStartsPastTheNotchAndStopsAtTheArrow() throws {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let zone = try #require(MenuBarHiding.peekZone(screen: screen, barHeight: 33, notchRight: 849, arrowFromRight: 300))
        #expect(zone.minX == 849 + MenuBarHiding.notchMargin)
        #expect(zone.maxX == 1212)
        #expect(zone.contains(CGPoint(x: 1000, y: 982)))
        #expect(!zone.contains(CGPoint(x: 1000, y: 940)))
        #expect(MenuBarHiding.peekZone(screen: screen, barHeight: 33, notchRight: 849, arrowFromRight: 610) == nil)
        // A second display to the right, without a notch: clear of the app's menus.
        let external = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let other = try #require(MenuBarHiding.peekZone(screen: external, barHeight: 24, notchRight: nil, arrowFromRight: 300))
        #expect(other.minX == 2664)
        #expect(other.maxX == 3132)
    }

    @Test func onlyMenusUnderTheBarCountAsOpen() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        func hangs(_ rect: CGRect, _ layer: Int) -> Bool { MenuBarHiding.hangs(rect, layer: layer, screen: screen, barHeight: 33) }
        #expect(hangs(CGRect(x: 1000, y: 33, width: 260, height: 300), 101))
        #expect(!hangs(CGRect(x: 1000, y: 33, width: 260, height: 300), 0))
        #expect(!hangs(CGRect(x: 1000, y: 0, width: 30, height: 33), 25))
        #expect(!hangs(CGRect(x: 0, y: 0, width: 1512, height: 982), 500))
        #expect(!hangs(CGRect(x: 600, y: 400, width: 260, height: 300), 101))
    }
}

@MainActor
struct MenuBarSettingsTests {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "MenuBarSettingsTests.\(UUID().uuidString)")!
    }

    @Test func everythingIsOffUntilAskedFor() {
        let settings = SettingsStore(defaults: makeDefaults())
        #expect(!settings.menuBarHidesIcons)
        #expect(!settings.menuBarCollapsed)
        #expect(settings.menuBarAutoHide == .never)
        #expect(settings.menuBarAutoHide.delay == nil)
        #expect(settings.menuBarShortcuts.isEmpty)
    }

    @Test func choicesPersist() {
        let defaults = makeDefaults()
        let settings = SettingsStore(defaults: defaults)
        settings.menuBarHidesIcons = true
        settings.menuBarCollapsed = true
        settings.menuBarAutoHide = .tenSeconds
        settings.menuBarReveal = .click
        settings.menuBarIcon = false
        settings.searchHotKey = nil
        settings.menuBarShortcuts = [.clean, .storage]

        let reloaded = SettingsStore(defaults: defaults)
        #expect(reloaded.menuBarHidesIcons)
        #expect(reloaded.menuBarCollapsed)
        #expect(reloaded.menuBarAutoHide == .tenSeconds)
        #expect(reloaded.menuBarReveal == .click)
        #expect(!reloaded.showsMenuBarIcon)
        #expect(reloaded.searchHotKey == nil)
        #expect(reloaded.menuBarShortcuts == [.clean, .storage])
    }

    @Test func unknownSavedValuesAreIgnored() {
        let defaults = makeDefaults()
        defaults.set(["storage", "secrets"], forKey: "menuBarShortcuts")
        defaults.set(7, forKey: "menuBarAutoHide")
        let settings = SettingsStore(defaults: defaults)
        #expect(settings.menuBarShortcuts == [.storage])
        #expect(settings.menuBarAutoHide == .never)
    }

    @Test func shortcutsToggleAndReorder() {
        let settings = SettingsStore(defaults: makeDefaults())
        settings.menuBarShortcutBinding(.storage).wrappedValue = true
        settings.menuBarShortcutBinding(.clean).wrappedValue = true
        #expect(settings.menuBarShortcuts == [.storage, .clean])
        settings.menuBarShortcutOrder.wrappedValue = [.clean, .health, .storage]
        #expect(settings.menuBarShortcuts == [.clean, .storage])
        #expect(Set(settings.menuBarShortcutOrder.wrappedValue) == Set(MenuBarShortcut.allCases))
        settings.menuBarShortcutBinding(.clean).wrappedValue = false
        #expect(settings.menuBarShortcuts == [.storage])
    }

    @Test func aShortcutOpensItsTabOrItsSection() {
        #expect(MenuBarShortcut.storage.target(tabs: [.now, .storage]) == .panel(.storage))
        #expect(MenuBarShortcut.storage.target(tabs: [.now]) == .section(.storage))
        #expect(MenuBarShortcut.activity.target(tabs: [.skills]) == .section(.running))
        #expect(MenuBarShortcut.clean.target(tabs: PanelBlock.allCases) == .section(.clean))
    }

    /// Writes the pane to PNGs when CLOVE_SNAPSHOT_DIR is set. Nothing otherwise.
    @Test func renderPane() throws {
        guard let dir = ProcessInfo.processInfo.environment["CLOVE_SNAPSHOT_DIR"] else { return }
        let settings = SettingsStore(defaults: makeDefaults())
        let model = AppModel(
            settings: settings,
            persistence: TagPersistence(fileURL: URL.temporaryDirectory.appending(path: "clove-menubar-tags.json"))
        )
        for isOn in [false, true] {
            settings.menuBarHidesIcons = isOn
            settings.menuBarShortcuts = isOn ? [.storage, .activity, .clean] : []
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let host = NSHostingView(rootView: MenuBarSettingsPane().environment(model))
                let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 820), styleMask: [.titled], backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.appearance = NSAppearance(named: appearance)
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: .now + 0.3)
                let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                window.appearance?.performAsCurrentDrawingAppearance {
                    host.cacheDisplay(in: host.bounds, to: rep)
                }
                let data = try #require(rep.representation(using: .png, properties: [:]))
                try data.write(to: URL(filePath: dir).appending(path: "menubar-\(isOn ? "on" : "off")-\(name).png"))
            }
        }
    }
}
