import AppKit

/// What a key press does in the history panel.
enum PanelKeyAction: Equatable {
    case moveUp
    case moveDown
    case activate
    case clearQuery
    case close
    case togglePin
    case delete
}

/// Keyboard shortcuts of the history panel, as a pure decision table.
///
/// ↑/↓ move the selection, Return picks, Esc clears the search or closes, ⌘P pins or unpins
/// and ⌘⌫ deletes the selected entry. ⌘⌫ therefore no longer deletes to the start of the line
/// in the search field; Esc clears it instead. While an input method is composing (marked text
/// in the search field), Return, the arrows and Esc belong to the input method.
enum PanelKeyHandling {
    /// Virtual key codes (`kVK_*` in Carbon's HIToolbox/Events.h).
    enum KeyCode {
        static let `return`: UInt16 = 0x24
        static let keypadEnter: UInt16 = 0x4C
        static let escape: UInt16 = 0x35
        static let delete: UInt16 = 0x33
        static let p: UInt16 = 0x23
        static let downArrow: UInt16 = 0x7D
        static let upArrow: UInt16 = 0x7E
    }

    /// Returns `nil` when the key must go on to the search field (or the input method).
    static func action(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        hasMarkedText: Bool,
        queryIsEmpty: Bool
    ) -> PanelKeyAction? {
        let modifiers = modifiers.intersection([.command, .control, .option, .shift])
        switch (keyCode, modifiers) {
        case (KeyCode.upArrow, []):
            return hasMarkedText ? nil : .moveUp
        case (KeyCode.downArrow, []):
            return hasMarkedText ? nil : .moveDown
        case (KeyCode.return, []), (KeyCode.keypadEnter, []):
            return hasMarkedText ? nil : .activate
        case (KeyCode.escape, []):
            if hasMarkedText { return nil }
            return queryIsEmpty ? .close : .clearQuery
        case (KeyCode.p, [.command]):
            return .togglePin
        case (KeyCode.delete, [.command]):
            return .delete
        default:
            return nil
        }
    }
}
