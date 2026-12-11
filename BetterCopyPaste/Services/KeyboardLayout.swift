import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Finds which physical key types a character in a keyboard layout, so the simulated ⌘V
/// matches what the user would press (for example on Dvorak, or AZERTY variants).
enum KeyboardLayout {
    /// Key code to post for ⌘V with the current input source. Recomputed on every call (it is
    /// cheap), so layout switches need no observation. Falls back to the ANSI V position when
    /// the layout has no "v" (Russian, Greek…) or no Unicode layout data: macOS also uses the
    /// ANSI positions for shortcuts on non-Latin layouts.
    @MainActor
    static func commandVKeyCode() -> CGKeyCode {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let layoutData = layoutData(of: source),
              let keyCode = keyCode(producing: "v", layoutData: layoutData, keyboardType: UInt32(LMGetKbdType()))
        else { return CGKeyCode(kVK_ANSI_V) }
        return keyCode
    }

    /// `kTISPropertyUnicodeKeyLayoutData` of an input source. TIS must be used on the main thread.
    @MainActor
    static func layoutData(of source: TISInputSource) -> Data? {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue()
        return data as Data
    }

    /// First key code in 0–127 that types `character`. Keys are translated with ⌘ held first,
    /// which is what shortcuts see (layouts such as "Dvorak – QWERTY ⌘" switch to QWERTY
    /// then), and without modifiers second.
    static func keyCode(producing character: String, layoutData: Data, keyboardType: UInt32) -> CGKeyCode? {
        let commandState = UInt32((cmdKey >> 8) & 0xFF)
        return layoutData.withUnsafeBytes { buffer -> CGKeyCode? in
            guard let base = buffer.baseAddress, buffer.count >= MemoryLayout<UCKeyboardLayout>.size else { return nil }
            let layout = base.assumingMemoryBound(to: UCKeyboardLayout.self)
            for modifiers in [commandState, 0] {
                for keyCode in UInt16(0)..<128 {
                    if translate(keyCode, modifiers: modifiers, layout: layout, keyboardType: keyboardType) == character {
                        return CGKeyCode(keyCode)
                    }
                }
            }
            return nil
        }
    }

    private static func translate(
        _ keyCode: UInt16,
        modifiers: UInt32,
        layout: UnsafePointer<UCKeyboardLayout>,
        keyboardType: UInt32
    ) -> String? {
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout,
            keyCode,
            UInt16(kUCKeyActionDisplay),
            modifiers,
            keyboardType,
            OptionBits(kUCKeyTranslateNoDeadKeysMask),
            &deadKeyState,
            characters.count,
            &length,
            &characters
        )
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length)
    }
}
