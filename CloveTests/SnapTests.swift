import ApplicationServices
import Foundation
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
}
