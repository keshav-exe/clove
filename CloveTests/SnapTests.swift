import AppKit
import ApplicationServices
import Foundation
import SwiftUI
import Testing
@testable import Clove

struct SnapLayoutTests {
    private let area = CGRect(x: 0, y: 33, width: 1500, height: 900)

    @Test func aWindowFillingTheScreenGivesUpHalf() {
        let pair = SnapLayout.pair(anchor: area, area: area)
        #expect(pair.anchor == CGRect(x: 0, y: 33, width: 750, height: 900))
        #expect(pair.partner == CGRect(x: 750, y: 33, width: 750, height: 900))
    }

    @Test func aSettledWindowStaysExactlyWhereItIs() {
        let mine = CGRect(x: 600, y: 33, width: 900, height: 900)
        let pair = SnapLayout.pair(anchor: mine, area: area)
        #expect(pair.anchor == mine)
        #expect(pair.partner == CGRect(x: 0, y: 33, width: 600, height: 900))
        #expect(pair.side == .leading)
    }

    @Test func aFloatingWindowTakesTheNearestCleanSplit() {
        let pair = SnapLayout.pair(anchor: CGRect(x: 100, y: 200, width: 520, height: 400), area: area)
        #expect(pair.anchor.width == 500)
        #expect(pair.side == .trailing)
    }

    @Test func snappingAgainNeverDrifts() {
        for gap in [CGFloat(0), 8] {
            let first = SnapLayout.pair(anchor: CGRect(x: 90, y: 90, width: 700, height: 500), area: area, gap: gap)
            let second = SnapLayout.pair(anchor: first.anchor, area: area, gap: gap)
            #expect(first == second)
            let flipped = SnapLayout.pair(anchor: first.anchor, area: area, side: .leading, gap: gap)
            #expect(SnapLayout.pair(anchor: flipped.anchor, area: area, gap: gap) == flipped)
        }
    }

    @Test func aTallScreenStacks() {
        let tall = CGRect(x: 0, y: 0, width: 1080, height: 1900)
        let pair = SnapLayout.pair(anchor: tall, area: tall)
        #expect(pair.partner == CGRect(x: 0, y: 950, width: 1080, height: 950))
    }

    @Test(arguments: 1...6) func tilesCoverTheScreenWithoutOverlapping(count: Int) {
        let tiles = SnapLayout.tiles(count: count, area: area)
        #expect(tiles.count == count)
        #expect(tiles.map { $0.width * $0.height }.reduce(0, +) == area.width * area.height)
        for (index, tile) in tiles.enumerated() {
            for other in tiles.dropFirst(index + 1) {
                let shared = tile.intersection(other)
                #expect(shared.isNull || shared.width * shared.height == 0)
            }
        }
        #expect(tiles.allSatisfy { $0.width * $0.height <= tiles[0].width * tiles[0].height })
    }

    @Test func aWindowThatWontShrinkIsGivenRoom() throws {
        let pair = SnapLayout.pair(anchor: area, area: area)
        #expect(SnapLayout.makingRoom(pair, partnerSize: pair.partner.size, area: area) == nil)
        let roomier = try #require(SnapLayout.makingRoom(pair, partnerSize: CGSize(width: 900, height: 900), area: area))
        #expect(roomier.partner.maxX == area.maxX)
        #expect(roomier.anchor.maxX == roomier.partner.minX)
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

    @Test func theLastChoiceIsEveryWindowInView() {
        let session = SnapSession(anchor: window(1, order: 0), candidates: [window(3, order: 2), window(2, order: 1), window(9, order: 3, minimized: true)], area: area, gap: 0)
        #expect(session.choices == 4)
        session.move(by: -1)
        #expect(session.picksAll)
        #expect(session.moves.map(\.window.id) == [1, 2, 3])
        session.move(by: 1)
        #expect(session.moves.map(\.window.id) == [1, 3])
    }

    @Test func arrowsPickTheSide() {
        let session = SnapSession(anchor: window(1, order: 0), candidates: [window(2, order: 1)], area: area, gap: 0)
        #expect(!session.offersAll)
        session.put(on: .leading)
        #expect(session.pair.partner.minX == 0)
        session.put(on: .trailing)
        #expect(session.pair.partner.maxX == area.maxX)
    }

    @Test func aStubbornWindowIsGivenRoomFromTheStart() {
        let session = SnapSession(
            anchor: window(1, order: 0), candidates: [window(2, order: 1)], area: area, gap: 0,
            floors: [2: CGSize(width: 1000, height: 900)]
        )
        #expect(session.pair.partner.width == 1000)
        #expect(session.pair.anchor.width == 500)
    }

    @Test func lateWindowsDontChangeWhatsPicked() {
        let session = SnapSession(anchor: window(1, order: 0), candidates: [window(2, order: 1), window(3, order: 2)], area: area, gap: 0)
        session.add([window(3, order: 2), window(4, order: 0, minimized: true)])
        #expect(session.candidates.map(\.id) == [2, 3, 4])
        #expect(session.picked?.id == 2)
        session.pickAll()
        session.add([window(5, order: 1, minimized: true)])
        #expect(session.picksAll)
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
