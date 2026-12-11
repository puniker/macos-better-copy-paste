import Carbon.HIToolbox
import XCTest
@testable import BetterCopyPaste

@MainActor
final class KeyboardLayoutTests: XCTestCase {
    private func layoutData(_ inputSourceID: String) throws -> Data {
        let filter = [kTISPropertyInputSourceID as String: inputSourceID] as CFDictionary
        guard let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = sources.first,
              let data = KeyboardLayout.layoutData(of: source)
        else { throw XCTSkip("Keyboard layout \(inputSourceID) is not installed") }
        return data
    }

    private func keyCode(_ inputSourceID: String) throws -> CGKeyCode? {
        KeyboardLayout.keyCode(producing: "v", layoutData: try layoutData(inputSourceID), keyboardType: UInt32(LMGetKbdType()))
    }

    func testCurrentLayoutGivesAValidKeyCode() {
        XCTAssertLessThan(KeyboardLayout.commandVKeyCode(), 128)
    }

    func testQwertyLayoutsUseTheANSIKey() throws {
        XCTAssertEqual(try keyCode("com.apple.keylayout.ABC"), CGKeyCode(kVK_ANSI_V))
        XCTAssertEqual(try keyCode("com.apple.keylayout.Spanish-ISO"), CGKeyCode(kVK_ANSI_V))
    }

    func testDvorakUsesItsOwnVKey() throws {
        // On Dvorak, "v" sits on the ANSI period key.
        XCTAssertEqual(try keyCode("com.apple.keylayout.Dvorak"), CGKeyCode(kVK_ANSI_Period))
    }

    func testLayoutWithoutLatinLettersFallsBackToTheANSIKey() throws {
        let code = try keyCode("com.apple.keylayout.Russian") ?? CGKeyCode(kVK_ANSI_V)
        XCTAssertEqual(code, CGKeyCode(kVK_ANSI_V))
    }

    func testTooShortLayoutDataGivesNil() {
        XCTAssertNil(KeyboardLayout.keyCode(producing: "v", layoutData: Data([0, 1]), keyboardType: 0))
    }
}
