import AppKit
import XCTest
@testable import BetterCopyPaste

final class PanelKeyHandlingTests: XCTestCase {
    private typealias Key = PanelKeyHandling.KeyCode

    private func action(
        _ keyCode: UInt16,
        _ modifiers: NSEvent.ModifierFlags = [],
        marked: Bool = false,
        queryIsEmpty: Bool = true
    ) -> PanelKeyAction? {
        PanelKeyHandling.action(keyCode: keyCode, modifiers: modifiers, hasMarkedText: marked, queryIsEmpty: queryIsEmpty)
    }

    func testNavigationAndActivation() {
        XCTAssertEqual(action(Key.upArrow), .moveUp)
        XCTAssertEqual(action(Key.downArrow), .moveDown)
        XCTAssertEqual(action(Key.return), .activate)
        XCTAssertEqual(action(Key.keypadEnter), .activate)
    }

    func testMarkedTextLetsTheInputMethodHandleKeys() {
        XCTAssertNil(action(Key.upArrow, marked: true))
        XCTAssertNil(action(Key.downArrow, marked: true))
        XCTAssertNil(action(Key.return, marked: true))
        XCTAssertNil(action(Key.keypadEnter, marked: true))
        XCTAssertNil(action(Key.escape, marked: true, queryIsEmpty: false))
    }

    func testEscapeClearsTheQueryOrCloses() {
        XCTAssertEqual(action(Key.escape, queryIsEmpty: false), .clearQuery)
        XCTAssertEqual(action(Key.escape, queryIsEmpty: true), .close)
    }

    func testCommandShortcuts() {
        XCTAssertEqual(action(Key.p, .command), .togglePin)
        XCTAssertEqual(action(Key.delete, .command), .delete)
        // Device-dependent flags such as Caps Lock or the function key do not matter.
        XCTAssertEqual(action(Key.p, [.command, .capsLock]), .togglePin)
    }

    func testOtherKeysGoToTheSearchField() {
        XCTAssertNil(action(Key.p))
        XCTAssertNil(action(Key.delete))
        XCTAssertNil(action(Key.return, .shift))
        XCTAssertNil(action(Key.upArrow, .command))
        XCTAssertNil(action(0x00))  // A
        XCTAssertNil(action(0x09, .command))  // ⌘V pastes into the search field
    }
}
