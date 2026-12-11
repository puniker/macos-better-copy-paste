import AppKit
import ImageIO
import UniformTypeIdentifiers
import os

enum PasteServiceError: Error {
    /// The entry no longer exists, or its text is missing.
    case contentUnavailable(id: Int64)
    /// The original image file is gone; the entry has been deleted.
    case imageFileMissing(id: Int64)
}

/// Puts history entries back on the pasteboard and, with Accessibility permission, pastes them
/// into the frontmost app.
@MainActor
final class PasteService {
    private let store: ClipStore
    private let imageStore: ImageStore?
    private let monitor: PasteboardMonitor?
    private let pasteboard: NSPasteboard
    private let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "PasteService")
    /// Kept alive while it may still be asked for TIFF data.
    private var tiffProvider: LazyTIFFProvider?

    init(store: ClipStore, imageStore: ImageStore?, monitor: PasteboardMonitor?, pasteboard: NSPasteboard = .general) {
        self.store = store
        self.imageStore = imageStore
        self.monitor = monitor
        self.pasteboard = pasteboard
    }

    /// Writes the full content of `item` to the pasteboard and moves the entry to the top.
    /// The resulting pasteboard change is not captured again by the monitor.
    func copy(_ item: ClipItem) async throws {
        switch item.kind {
        case .text:
            guard let text = try await store.fullText(id: item.id) else {
                throw PasteServiceError.contentUnavailable(id: item.id)
            }
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        case .image:
            try await writeImage(of: item)
        }
        monitor?.ignoreChangeCount(pasteboard.changeCount)
        try await store.touch(id: item.id)
    }

    /// Writes the original bytes with their original type. Unless the original already is TIFF,
    /// TIFF is also offered lazily for apps that only accept it: it is converted from the file
    /// only if some app asks for it.
    private func writeImage(of item: ClipItem) async throws {
        guard let imageStore, let imagePath = item.imagePath else {
            throw PasteServiceError.contentUnavailable(id: item.id)
        }
        guard await imageStore.filesExist([imagePath]) else {
            // Nothing can bring it back: drop the entry so it is not offered again.
            try await store.delete(id: item.id)
            throw PasteServiceError.imageFileMissing(id: item.id)
        }
        let data = try await imageStore.readData(relativePath: imagePath)
        let type = NSPasteboard.PasteboardType(item.imageType ?? UTType.png.identifier)

        let pasteboardItem = NSPasteboardItem()
        pasteboardItem.setData(data, forType: type)
        tiffProvider = nil
        if type != .tiff, let fileURL = imageStore.url(forRelativePath: imagePath) {
            let provider = LazyTIFFProvider(fileURL: fileURL)
            pasteboardItem.setDataProvider(provider, forTypes: [.tiff])
            tiffProvider = provider
        }
        pasteboard.clearContents()
        pasteboard.writeObjects([pasteboardItem])
    }

    /// Copies `item` and, if the app is trusted for Accessibility, simulates Command-V in the
    /// frontmost app. Without the permission it only copies and the user pastes manually.
    /// The caller must hide the panel first so the target app receives the keystroke.
    func paste(_ item: ClipItem) async {
        do {
            try await copy(item)
        } catch {
            logger.error("Could not copy clip: \(String(describing: error), privacy: .public)")
            NSSound.beep()
            return
        }
        guard AXIsProcessTrusted() else {
            logger.debug("Accessibility permission not granted; copied without pasting")
            return
        }
        // Give the previous app a moment to become key again after the panel closes.
        try? await Task.sleep(nanoseconds: Self.pasteDelayNanoseconds)
        Self.postCommandV()
    }

    private static let pasteDelayNanoseconds: UInt64 = 80_000_000

    private static func postCommandV() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyCode = KeyboardLayout.commandVKeyCode()
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else { return }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    /// Asks the system to show the Accessibility permission prompt if the app is not trusted yet.
    /// Returns whether the app is currently trusted. Intended for the settings window.
    @discardableResult
    static func requestAccessibilityPermission() -> Bool {
        AXIsProcessTrustedWithOptions([accessibilityPromptKey: true] as CFDictionary)
    }

    /// Value of `kAXTrustedCheckOptionPrompt`; the literal avoids referencing a mutable C global.
    nonisolated static let accessibilityPromptKey = "AXTrustedCheckOptionPrompt"
}

/// Converts a stored image to TIFF only when a pasteboard reader requests that type.
private final class LazyTIFFProvider: NSObject, NSPasteboardItemDataProvider {
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard type == .tiff, let data = Self.tiffData(from: fileURL) else { return }
        item.setData(data, forType: .tiff)
    }

    private static func tiffData(from url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.tiff.identifier as CFString, 1, nil)
        else { return nil }
        // Copies the image with its metadata, including orientation.
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
