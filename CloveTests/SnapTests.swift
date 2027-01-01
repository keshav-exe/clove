import AppKit
import ApplicationServices
import Foundation
import SwiftUI
import Testing
@testable import Clove

struct SnapLayoutTests {
    private let area = CGRect(x: 0, y: 33, width: 1500, height: 900)

    private func solve(_ arrangement: SnapArrangement, _ count: Int, share: CGFloat = 0.5, in area: CGRect, gap: CGFloat = 0, limits: [Int: SnapLayout.Limits] = [:]) -> [CGRect] {
        let node = arrangement.node(count: count, share: share, isWide: area.width >= area.height)
        let frames = SnapLayout.solve(node, in: area, gap: gap, limits: limits)
        return (0..<count).compactMap { frames[$0] }
    }

    @Test func aWindowFillingTheScreenGivesUpHalf() {
        let pairing = SnapLayout.pairing(anchor: area, area: area)
        #expect(pairing.share == 0.5)
        #expect(solve(.pair, 2, in: area) == [CGRect(x: 0, y: 33, width: 750, height: 900), CGRect(x: 750, y: 33, width: 750, height: 900)])
    }

    @Test func aSettledWindowKeepsItsSizeAndSide() {
        let pairing = SnapLayout.pairing(anchor: CGRect(x: 600, y: 33, width: 900, height: 900), area: area)
        #expect(pairing.share == 0.6)
        #expect(pairing.side == .leading)
    }

    @Test func aFloatingWindowTakesTheNearestCleanSplit() {
        let pairing = SnapLayout.pairing(anchor: CGRect(x: 100, y: 200, width: 520, height: 400), area: area)
        #expect(pairing.share == CGFloat(1) / 3)
        #expect(pairing.side == .trailing)
    }

    @Test func aTallScreenStacks() {
        let tall = CGRect(x: 0, y: 0, width: 1080, height: 1900)
        #expect(solve(.pair, 2, in: tall)[1] == CGRect(x: 0, y: 950, width: 1080, height: 950))
    }

    private static let layouts: [(SnapArrangement, Int)] = [(.pair, 2), (.stack, 3), (.columns, 3), (.grid, 4), (.everything, 5), (.everything, 6)]

    @Test(arguments: layouts, [0.25, 1 / 3, 0.5, 2 / 3] as [CGFloat])
    func everyLayoutCoversTheScreenWithoutOverlapping(layout: (SnapArrangement, Int), share: CGFloat) {
        for area in [area, CGRect(x: 0, y: 0, width: 901, height: 1603)] {
            let frames = solve(layout.0, layout.1, share: share, in: area)
            #expect(frames.count == layout.1)
            #expect(frames.map { $0.width * $0.height }.reduce(0, +) == area.width * area.height)
            #expect(overlaps(frames) == 0)
        }
    }

    @Test func gapsAreTheSameEverywhere() {
        let frames = solve(.grid, 4, in: area, gap: 8)
        #expect(frames[0].minX == area.minX + 8 && frames[0].minY == area.minY + 8)
        #expect(frames[1].minX - frames[0].maxX == 8)
        #expect(frames[3].minY - frames[0].maxY == 8)
        #expect(frames[2].maxX == area.maxX - 8 && frames[2].maxY == area.maxY - 8)
    }

    @Test func aWindowThatWontShrinkIsGivenRoom() {
        var wide = SnapLayout.Limits()
        wide.min.width = 900
        #expect(solve(.pair, 2, in: area, limits: [1: wide]).map(\.width) == [600, 900])
        // In a stack its neighbour above or below gets the same width, and yours gives way.
        let stack = solve(.stack, 3, in: area, limits: [2: wide])
        #expect(stack.map(\.width) == [600, 900, 900])
        #expect(overlaps(stack) == 0)
        // Three columns: the other two share what's left.
        #expect(solve(.columns, 3, share: 1 / 3, in: area, limits: [1: wide]).map(\.width) == [300, 900, 300])
    }

    @Test func aWindowThatWontGrowLeavesTheRestToOthers() {
        var fixed = SnapLayout.Limits()
        fixed.max.width = 500
        #expect(solve(.pair, 2, in: area, limits: [1: fixed]).map(\.width) == [1000, 500])
    }

    @Test func limitsAreLearnedAndForgotten() {
        let asked = CGSize(width: 500, height: 800)
        let limits = SnapLayout.Limits().learning(asked: asked, got: CGSize(width: 700, height: 800))
        #expect(limits.min == CGSize(width: 700, height: 0))
        // A terminal rounding down to whole rows isn't a limit.
        #expect(SnapLayout.Limits().learning(asked: asked, got: CGSize(width: 494, height: 789)) == .init())
        #expect(limits.allowing(CGSize(width: 600, height: 800)) == .init())
        #expect(limits.allowing(CGSize(width: 900, height: 800)) == limits)
    }

    private func overlaps(_ frames: [CGRect]) -> CGFloat {
        frames.indices.flatMap { a in frames.indices.filter { $0 > a }.map { frames[a].intersection(frames[$0]) } }
            .map { $0.isNull ? 0 : $0.width * $0.height }.reduce(0, +)
    }

    @Test func movesStartAndEndExactly() {
        #expect(WindowMover.progress(0) == 0)
        #expect(WindowMover.progress(1) == 1)
        let steps = stride(from: 0.0, through: 1, by: 0.05).map(WindowMover.progress)
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 })
    }
}

@MainActor
struct SnapSessionTests {
    private let area = CGRect(x: 0, y: 0, width: 1500, height: 900)

    private func window(_ id: UInt32, order: Int, minimized: Bool = false) -> DesktopWindow {
        DesktopWindow(
            id: id, pid: 1, handle: WindowHandle(element: AXUIElementCreateSystemWide()), title: "\(id)",
            frame: CGRect(x: 100, y: 100, width: 600, height: 400), isMinimized: minimized, isFullScreen: false, stackOrder: order
        )
    }

    @Test func tappingWalksThroughEveryWindow() {
        var rotation = SnapRotation()
        // Each snap brings the last pick to the front of the stack.
        #expect(rotation.order([2, 3, 4], anchor: 1).first == 2)
        rotation.use(2)
        #expect(rotation.order([2, 3, 4], anchor: 1).first == 3)
        rotation.use(3)
        #expect(rotation.order([3, 2, 4], anchor: 1).first == 4)
        rotation.use(4)
        #expect(rotation.order([4, 3, 2], anchor: 1).first == 2)
        // From another window it starts fresh.
        #expect(rotation.order([4, 3, 1], anchor: 2).first == 4)
    }

    private func session(_ count: Int, anchor: CGRect? = nil, gap: CGFloat = 0, limits: [CGWindowID: SnapLayout.Limits] = [:], screens: [CGRect] = []) -> SnapSession {
        var mine = window(1, order: 0)
        if let anchor {
            mine = DesktopWindow(id: 1, pid: 1, handle: mine.handle, title: "1", frame: anchor, isMinimized: false, isFullScreen: false, stackOrder: 0)
        }
        return SnapSession(
            anchor: mine, candidates: (1..<max(count, 1)).map { window(UInt32($0 + 1), order: $0) },
            areas: [area] + screens, gap: gap, limits: limits
        )
    }

    private func frames(_ session: SnapSession) -> [CGWindowID: CGRect] {
        Dictionary(uniqueKeysWithValues: session.moves.map { ($0.window.id, $0.frame) })
    }

    @Test func layoutsShowUpAsThereAreWindowsForThem() {
        #expect(session(1).offered == [.single])
        #expect(session(2).offered == [.pair, .single])
        #expect(session(3).offered == [.pair, .stack, .columns, .single])
        #expect(session(4).offered == [.pair, .stack, .columns, .grid, .single])
        #expect(session(6).offered == SnapArrangement.allCases)
    }

    @Test func bracketsGoRoundTheLayouts() {
        let session = session(3)
        let seen = (0..<4).map { _ in
            session.stepArrangement(by: 1)
            return session.arrangement
        }
        #expect(seen == [.stack, .columns, .single, .pair])
        let last = session.offered.last
        session.use(session.offered[0])
        session.stepArrangement(by: -1)
        #expect(session.arrangement == last)
        session.stepArrangement(by: 1)
        #expect(session.arrangement == session.offered[0])
    }

    @Test func thePickedWindowComesSecondAndNobodyTwice() {
        let session = session(5)
        session.use(.grid)
        session.pick(4)
        #expect(session.windows.map(\.id) == [1, 4, 2, 3])
    }

    @Test func snappingAgainNeverDrifts() {
        for gap in [CGFloat(0), 8] {
            let start = session(2, anchor: CGRect(x: 90, y: 90, width: 700, height: 500), gap: gap)
            let first = frames(start)
            #expect(frames(session(2, anchor: first[1], gap: gap)) == first)
            let flipped = session(2, anchor: first[1], gap: gap)
            flipped.press(.left)
            let second = frames(flipped)
            #expect(second[1]?.width == first[1]?.width)
            #expect(frames(session(2, anchor: second[1], gap: gap)) == second)
        }
    }

    @Test func arrowsPickTheSide() {
        let session = session(2)
        session.press(.left)
        #expect(frames(session)[2]?.minX == 0)
        session.press(.right)
        #expect(frames(session)[2]?.maxX == area.maxX)
    }

    @Test func sizeGoesInCleanSteps() {
        let session = session(3)
        session.use(.stack)
        session.resize(by: 1)
        #expect(frames(session)[1]?.width == 1000)
        session.resize(by: 1)
        session.resize(by: 1)
        #expect(frames(session)[1]?.width == 1125)
        for _ in 0..<9 { session.resize(by: -1) }
        #expect(frames(session)[1]?.width == 375)
    }

    @Test func arrowsPushOneWindowIntoCorners() {
        let session = session(1)
        #expect(frames(session)[1] == area)
        session.press(.left)
        #expect(frames(session)[1] == CGRect(x: 0, y: 0, width: 750, height: 900))
        session.press(.down)
        #expect(frames(session)[1] == CGRect(x: 0, y: 450, width: 750, height: 450))
        session.press(.right)
        session.press(.right)
        session.press(.up)
        #expect(frames(session)[1] == CGRect(x: 750, y: 0, width: 750, height: 900))
        session.move(by: 1)
        #expect(frames(session)[1] == CGRect(x: 188, y: 113, width: 1125, height: 675))
    }

    @Test func theNextScreenTakesTheWholeLayout() {
        let other = CGRect(x: 1500, y: 0, width: 1000, height: 800)
        let session = session(2, screens: [other])
        session.nextScreen()
        #expect(session.moves.allSatisfy { other.contains($0.frame) })
        session.nextScreen()
        #expect(session.moves.allSatisfy { area.contains($0.frame) })
    }

    @Test func aStubbornWindowIsGivenRoomFromTheStart() {
        var wide = SnapLayout.Limits()
        wide.min.width = 1000
        let session = session(2, limits: [2: wide])
        #expect(frames(session)[2]?.width == 1000)
        #expect(frames(session)[1]?.width == 500)
    }

    @Test func aRefusalMovesEveryoneElse() {
        let session = session(3)
        session.use(.columns)
        var landed = frames(session)
        #expect(session.settle(landed).isEmpty)
        landed[3]?.size.width = 800
        let fixes = session.settle(landed)
        #expect(Set(fixes.map(\.window.id)) == [1, 2, 3])
        #expect(frames(session)[3] == CGRect(x: 700, y: 0, width: 800, height: 900))
        #expect(frames(session)[1]?.width == 350)
    }

    @Test func lateWindowsDontChangeWhatsPicked() {
        let session = session(3)
        session.add([window(3, order: 2), window(4, order: 0, minimized: true)])
        #expect(session.candidates.map(\.id) == [2, 3, 4])
        #expect(session.picked?.id == 2)
    }
}

/// Writes the picker, one image per layout, to CLOVE_SNAPSHOT_DIR when it's set.
@MainActor
struct SnapPickerSnapshots {
    @Test func renderPicker() throws {
        guard let folder = ProcessInfo.processInfo.environment["CLOVE_SNAPSHOT_DIR"] else { return }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.prefix(6)
        let windows = apps.enumerated().map { index, app in
            DesktopWindow(
                id: UInt32(index + 1), pid: app.processIdentifier, handle: WindowHandle(element: AXUIElementCreateSystemWide()), title: "Window \(index + 1)",
                frame: CGRect(x: 100, y: 100, width: 700, height: 500), isMinimized: index == 4, isFullScreen: false, stackOrder: index
            )
        }
        for arrangement in SnapArrangement.allCases {
            let area = CGRect(x: 0, y: 0, width: 1500, height: 900)
            let session = SnapSession(anchor: windows[0], candidates: Array(windows.dropFirst()), areas: [area, area], gap: 8)
            session.use(arrangement)
            let host = NSHostingView(rootView: SnapPicker(session: session, canPutBack: true).padding(40).background(Color(white: 0.3)).environment(\.colorScheme, .dark))
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(folder)/picker-\(arrangement.rawValue).png"))

            // The whole screen, panes and all.
            let model = SnapStage.Model()
            (model.session, model.isShown, model.canPutBack) = (session, true, true)
            let stage = NSHostingView(rootView: SnapStageView(model: model).background(Color(white: 0.35)))
            stage.frame = area
            stage.layoutSubtreeIfNeeded()
            let whole = try #require(stage.bitmapImageRepForCachingDisplay(in: stage.bounds))
            stage.cacheDisplay(in: stage.bounds, to: whole)
            try whole.representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(folder)/stage-\(arrangement.rawValue).png"))
        }
    }
}

/// Dragging one snapped window's edge.
struct SnapFollowingTests {
    /// Two over two, with a gap of 8.
    private let grid: [CGWindowID: CGRect] = [
        1: CGRect(x: 8, y: 8, width: 700, height: 400), 2: CGRect(x: 716, y: 8, width: 700, height: 400),
        3: CGRect(x: 8, y: 416, width: 700, height: 400), 4: CGRect(x: 716, y: 416, width: 700, height: 400),
    ]

    @Test func theWholeLineMoves() {
        var wider = grid[1]!
        wider.size.width = 800
        let moved = SnapLayout.following(1, to: wider, in: grid, gap: 8)
        #expect(moved == [
            2: CGRect(x: 816, y: 8, width: 600, height: 400),
            3: CGRect(x: 8, y: 416, width: 800, height: 400),
            4: CGRect(x: 816, y: 416, width: 600, height: 400),
        ])
    }

    @Test func aCornerMovesBothWays() {
        let moved = SnapLayout.following(4, to: CGRect(x: 616, y: 316, width: 800, height: 500), in: grid, gap: 8)
        #expect(moved[1] == CGRect(x: 8, y: 8, width: 600, height: 300))
        #expect(moved[2] == CGRect(x: 616, y: 8, width: 800, height: 300))
        #expect(moved[3] == CGRect(x: 8, y: 316, width: 600, height: 500))
    }

    @Test func anEdgeWithNobodyBehindItMovesAlone() {
        let moved = SnapLayout.following(1, to: CGRect(x: 100, y: 8, width: 608, height: 400), in: grid, gap: 8)
        #expect(moved.isEmpty)
    }

    @Test func itStopsWhereTheNeighbourDoes() {
        var limit = SnapLayout.Limits()
        limit.min.width = 500
        let pair = grid.filter { $0.key < 3 }
        let moved = SnapLayout.following(1, to: CGRect(x: 8, y: 8, width: 1200, height: 400), in: pair, gap: 8, limits: [2: limit])
        #expect(moved[2] == CGRect(x: 916, y: 8, width: 500, height: 400))
        // Yours comes back to meet it.
        #expect(moved[1] == CGRect(x: 8, y: 8, width: 900, height: 400))
    }
}

struct SavedArrangementTests {
    private func place(_ app: String, _ title: String) -> SavedArrangement.Window {
        .init(app: app, appName: app, title: title, frame: .zero, screen: 0)
    }

    @Test func aTitleWinsOverAnyWindowOfTheApp() {
        let places = [place("a", "gone"), place("a", "notes"), place("b", "x"), place("c", "y")]
        let match = SavedArrangement.match(places, with: [("a", "notes"), ("b", "other"), ("a", "new")])
        #expect(match == [0: 2, 1: 0, 2: 1])
    }

    @Test func framesSurviveAnotherScreen() {
        let small = CGRect(x: 0, y: 33, width: 1500, height: 900), big = CGRect(x: -100, y: 0, width: 3000, height: 1800)
        let frame = CGRect(x: 750, y: 33, width: 750, height: 450)
        let fraction = SavedArrangement.fraction(frame, of: small)
        #expect(SavedArrangement.frame(fraction, in: small) == frame)
        #expect(SavedArrangement.frame(fraction, in: big) == CGRect(x: 1400, y: 0, width: 1500, height: 900))
    }

    @Test func buriedWindowsAreLeftOut() {
        func window(_ id: UInt32, _ frame: CGRect) -> DesktopWindow {
            DesktopWindow(id: id, pid: 1, handle: WindowHandle(element: AXUIElementCreateSystemWide()), title: "", frame: frame, isMinimized: false, isFullScreen: false)
        }
        let seen = SavedArrangement.visible([
            window(1, CGRect(x: 0, y: 0, width: 800, height: 900)), window(2, CGRect(x: 50, y: 50, width: 600, height: 600)),
            window(3, CGRect(x: 400, y: 0, width: 1000, height: 900)),
        ])
        #expect(seen.map(\.id) == [1, 3])
    }

    @Test @MainActor func theyreKeptBetweenLaunches() throws {
        let defaults = try #require(UserDefaults(suiteName: "clove-arrangements-\(UUID())"))
        let saved = SavedArrangement(name: "Coding", windows: [place("a", "b")])
        SettingsStore(defaults: defaults).windowArrangements = [saved]
        #expect(SettingsStore(defaults: defaults).windowArrangements == [saved])
    }
}

/// Clove's own windows are answered for on the thread that asks, and crash the
/// app when that isn't the main one.
@MainActor
struct SnapOwnWindowTests {
    @Test func cloveCanSnapItsOwnWindow() async throws {
        let window = NSWindow(
            contentRect: CGRect(x: 200, y: 200, width: 500, height: 400),
            styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = "Snap me"
        window.orderFrontRegardless()
        defer { window.close() }

        let found = await Task.detached { DesktopWindows.windows(of: getpid()) }.value
        let mine = try #require(found.first { $0.title == "Snap me" })
        #expect(mine.id == CGWindowID(window.windowNumber))

        await Task.detached { mine.handle.raise() }.value
        let goal = CGRect(x: 120, y: 120, width: 640, height: 480)
        let started = ContinuousClock.now
        let landed = await WindowMover.move([.init(window: mine, frame: goal)], animated: true)
        #expect(landed[mine.id] == goal)
        #expect(window.frame.size == goal.size)
        #expect(ContinuousClock.now - started < .milliseconds(600))
    }
}

@MainActor
struct PermissionGuideTests {
    private let area = CGRect(x: 0, y: 0, width: 1500, height: 900)
    private let card = CGSize(width: 400, height: 100)

    private func place(_ window: CGRect) -> CGPoint {
        PermissionGuide.place(for: card, beside: window, in: area)
    }

    @Test func theCardSitsUnderTheListWhenThereIsRoom() {
        #expect(place(CGRect(x: 300, y: 250, width: 730, height: 600)) == CGPoint(x: 580, y: 136))
    }

    @Test func otherwiseItSitsBesideTheWindow() {
        #expect(place(CGRect(x: 260, y: 60, width: 740, height: 700)) == CGPoint(x: 1014, y: 60))
        #expect(place(CGRect(x: 600, y: 60, width: 740, height: 700)) == CGPoint(x: 186, y: 60))
    }

    @Test(arguments: [CGRect(x: 380, y: 60, width: 740, height: 700), CGRect(x: 1000, y: -40, width: 730, height: 600)])
    func itStaysOnScreenAndClearOfTheAddButton(window: CGRect) {
        let rect = CGRect(origin: place(window), size: card)
        #expect(area.contains(rect))
        // The + button: the bottom left of the list, after the sidebar.
        #expect(!rect.intersects(CGRect(x: window.minX + 230, y: window.minY, width: 60, height: 40)))
    }

    /// Writes the card in each state to CLOVE_SNAPSHOT_DIR, when it's set.
    @Test func renderCard() throws {
        guard let folder = ProcessInfo.processInfo.environment["CLOVE_SNAPSHOT_DIR"] else { return }
        for permission in [MacPermission.accessibility, .fullDisk] {
            for phase in [PermissionGuide.Model.Phase.ready, .dropped, .done] {
                let model = PermissionGuide.Model()
                model.permission = permission
                model.phase = phase
                model.isShown = true
                let host = NSHostingView(rootView: PermissionCard(model: model) {}.background(Color(white: 0.2)))
                host.frame = CGRect(origin: .zero, size: PermissionCard.canvas)
                host.layoutSubtreeIfNeeded()
                let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: image)
                try image.representation(using: .png, properties: [:])?.write(to: URL(filePath: "\(folder)/card-\(permission.rawValue)-\(phase).png"))
            }
        }
    }
}

@MainActor
struct SnapClarityTests {
    /// macOS 27 gave Siri ⇧⌘Space and ⇧⌘6.
    @Test func noKeyIsAlsoSiris() {
        let siri: Set<KeyChord> = [.init(keyCode: 49, modifiers: [.command, .shift]), .init(keyCode: 22, modifiers: [.command, .shift])]
        #expect(SystemShortcuts.clash(with: SystemShortcuts.snapping(.defaultSnap) + [.default, .defaultSearch], in: siri) == nil)
        #expect(SystemShortcuts.clash(with: Array(siri.prefix(1)), in: siri) != nil)
    }

    @Test func aClashInTheHeldKeysIsCaught() {
        let dock = KeyChord(keyCode: 2, modifiers: [.command, .option])
        #expect(SystemShortcuts.clash(with: SystemShortcuts.snapping(.init(keyCode: 50, modifiers: [.command, .option])), in: [dock]) == dock)
    }

    /// Whatever this Mac has on, Clove's own keys stay clear of it.
    @Test func heldKeysAreClearOfThisMac() {
        #expect(SystemShortcuts.clash(with: SystemShortcuts.snapping(.defaultSnap)) == nil)
    }

    @Test func labelsStayOutFromUnderThePicker() {
        let picker = CGRect(x: 550, y: 250, width: 400, height: 400)
        let half = CGRect(x: 8, y: 8, width: 738, height: 884)
        for pane in [CGRect(x: 0, y: 0, width: 1500, height: 900), CGRect(x: 500, y: 0, width: 500, height: 900), half] {
            let centre = SnapPane.labelCentre(in: pane, avoiding: picker)
            let size = SnapPane.labelSize
            #expect(!CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height).intersects(picker))
            #expect(pane.contains(centre))
        }
        #expect(SnapPane.labelCentre(in: half, avoiding: picker).y == half.midY)
    }
}
