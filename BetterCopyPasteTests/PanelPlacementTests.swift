import XCTest
@testable import BetterCopyPaste

final class PanelPlacementTests: XCTestCase {
    private let size = CGSize(width: 360, height: 420)
    /// 1440×900 screen with a 25 pt menu bar and no Dock.
    private let visibleFrame = CGRect(x: 0, y: 0, width: 1440, height: 875)

    func testPanelSitsBelowStatusItemAlignedToItsLeftEdge() {
        let item = CGRect(x: 1000, y: 875, width: 24, height: 25)
        let frame = PanelPlacement.frame(for: size, belowStatusItem: item, visibleFrame: visibleFrame)
        XCTAssertEqual(frame.minX, 1000)
        XCTAssertEqual(frame.maxY, 875 - PanelPlacement.statusItemGap)
        XCTAssertEqual(frame.size, size)
    }

    func testPanelUnderStatusItemNearRightEdgeStaysOnScreen() {
        let item = CGRect(x: 1420, y: 875, width: 24, height: 25)
        let frame = PanelPlacement.frame(for: size, belowStatusItem: item, visibleFrame: visibleFrame)
        XCTAssertEqual(frame.maxX, visibleFrame.maxX)
        XCTAssertTrue(visibleFrame.contains(frame))
    }

    func testPanelUnderStatusItemNearLeftEdgeStaysOnScreen() {
        let item = CGRect(x: -10, y: 875, width: 24, height: 25)
        let frame = PanelPlacement.frame(for: size, belowStatusItem: item, visibleFrame: visibleFrame)
        XCTAssertEqual(frame.minX, visibleFrame.minX)
        XCTAssertTrue(visibleFrame.contains(frame))
    }

    func testClampKeepsTopLeftWhenFrameIsLargerThanScreen() {
        let small = CGRect(x: 100, y: 50, width: 300, height: 300)
        let frame = PanelPlacement.clamp(CGRect(x: 500, y: -100, width: 400, height: 500), to: small)
        XCTAssertEqual(frame.minX, small.minX)
        XCTAssertEqual(frame.maxY, small.maxY)
    }

    func testVisibleFrameOfScreenContainingPoint() {
        let main = (frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visibleFrame: visibleFrame)
        let left = (
            frame: CGRect(x: -1920, y: -200, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: -200, width: 1920, height: 1055)
        )
        let fallback = CGRect(x: 1, y: 2, width: 3, height: 4)
        let screens = [main, left]

        XCTAssertEqual(PanelPlacement.visibleFrame(containing: CGPoint(x: 700, y: 400), screens: screens, fallback: fallback), main.visibleFrame)
        XCTAssertEqual(PanelPlacement.visibleFrame(containing: CGPoint(x: -500, y: -100), screens: screens, fallback: fallback), left.visibleFrame)
        XCTAssertEqual(PanelPlacement.visibleFrame(containing: CGPoint(x: 5000, y: 5000), screens: screens, fallback: fallback), fallback)
    }
}

final class PanelCursorPlacementTests: XCTestCase {
    private let size = CGSize(width: 360, height: 420)
    private let visibleFrame = CGRect(x: 0, y: 70, width: 1440, height: 805)
    private var offset: CGFloat { PanelPlacement.cursorOffset }

    private func frame(at cursor: CGPoint, in visibleFrame: CGRect? = nil) -> CGRect {
        PanelPlacement.frame(for: size, atCursor: cursor, visibleFrame: visibleFrame ?? self.visibleFrame)
    }

    func testTopLeftCornerFollowsCursorWithOffset() {
        let result = frame(at: CGPoint(x: 600, y: 700))
        XCTAssertEqual(result.minX, 600 + offset)
        XCTAssertEqual(result.maxY, 700 - offset)
        XCTAssertEqual(result.size, size)
    }

    func testCursorNearTopLeftCorner() {
        let result = frame(at: CGPoint(x: 0, y: visibleFrame.maxY + 20))
        XCTAssertEqual(result.minX, offset)
        XCTAssertEqual(result.maxY, visibleFrame.maxY)
        XCTAssertTrue(visibleFrame.contains(result))
    }

    func testCursorNearTopRightCorner() {
        let result = frame(at: CGPoint(x: visibleFrame.maxX - 1, y: visibleFrame.maxY - 1))
        XCTAssertEqual(result.maxX, visibleFrame.maxX)
        XCTAssertTrue(visibleFrame.contains(result))
    }

    func testCursorNearBottomLeftCorner() {
        let result = frame(at: CGPoint(x: 1, y: visibleFrame.minY + 1))
        XCTAssertEqual(result.minY, visibleFrame.minY)
        XCTAssertEqual(result.minX, 1 + offset)
        XCTAssertTrue(visibleFrame.contains(result))
    }

    func testCursorNearBottomRightCorner() {
        let result = frame(at: CGPoint(x: visibleFrame.maxX - 1, y: visibleFrame.minY + 1))
        XCTAssertEqual(result.maxX, visibleFrame.maxX)
        XCTAssertEqual(result.minY, visibleFrame.minY)
        XCTAssertTrue(visibleFrame.contains(result))
    }

    func testCursorOnSecondScreenWithNegativeOrigin() {
        let main = (frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visibleFrame: visibleFrame)
        let left = (
            frame: CGRect(x: -1920, y: -300, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: -300, width: 1920, height: 1055)
        )
        let screens = [main, left]

        let cursor = CGPoint(x: -100, y: -250)
        let screenFrame = PanelPlacement.visibleFrame(containing: cursor, screens: screens, fallback: main.visibleFrame)
        XCTAssertEqual(screenFrame, left.visibleFrame)

        let result = frame(at: cursor, in: screenFrame)
        XCTAssertTrue(left.visibleFrame.contains(result))
        XCTAssertEqual(result.maxX, left.visibleFrame.maxX)
        XCTAssertEqual(result.minY, left.visibleFrame.minY)

        let middle = frame(at: CGPoint(x: -1000, y: 400), in: screenFrame)
        XCTAssertEqual(middle.minX, -1000 + offset)
        XCTAssertEqual(middle.maxY, 400 - offset)
    }
}
