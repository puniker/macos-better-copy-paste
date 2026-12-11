import AppKit
import UniformTypeIdentifiers
import os

/// Content extracted from the pasteboard.
enum PasteboardContent: Equatable, Sendable {
    case text(String)
    /// Original image bytes and their pasteboard type.
    case image(data: Data, type: NSPasteboard.PasteboardType)
}

/// Something that extracts capturable content from a pasteboard. Called off the main thread by
/// `CapturePipeline`.
protocol PasteboardReading: Sendable {
    func read(from pasteboard: NSPasteboard) -> PasteboardContent?
}

/// Reads capturable content from a pasteboard.
///
/// Decision rule:
/// 1. Anything containing a file URL (copies from Finder) is ignored in this version.
/// 2. Supported image types, by preference: JPEG, HEIC, PNG, then TIFF (original, compact
///    formats first; TIFF is the last resort).
/// 3. When there is both non-blank text and a supported image, the image is kept only if the
///    owner's preferred (first) type is one of the image types; otherwise the text is kept.
///    Office apps and browsers list text first and give text; "Copy Image" gives an image.
/// 4. Only an image: the image.
/// Text above `maxTextBytes` (UTF-8) and images above `maxImageBytes` are skipped.
struct PasteboardReader: PasteboardReading {
    private static let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "PasteboardReader")

    static let imageTypes: [NSPasteboard.PasteboardType] = [
        NSPasteboard.PasteboardType(UTType.jpeg.identifier),
        NSPasteboard.PasteboardType(UTType.heic.identifier),
        .png,
        .tiff,
    ]

    /// Maximum text size in UTF-8 bytes; anything larger is skipped.
    let maxTextBytes: Int
    /// Maximum image data size in bytes; anything larger is skipped.
    let maxImageBytes: Int

    init(
        maxTextBytes: Int = CaptureLimits.maxTextBytes,
        maxImageBytes: Int = Preferences.defaultMaxImageBytes
    ) {
        self.maxTextBytes = maxTextBytes
        self.maxImageBytes = maxImageBytes
    }

    func read(from pasteboard: NSPasteboard) -> PasteboardContent? {
        let types = pasteboard.types ?? []
        if types.contains(.fileURL) {
            Self.logger.debug("Skipped file copy")
            return nil
        }

        let imageType = Self.imageTypes.first { types.contains($0) }
        if let imageType, let preferred = types.first, Self.imageTypes.contains(preferred) {
            return readImage(from: pasteboard, type: imageType)
        }
        if let string = pasteboard.string(forType: .string), Self.hasVisibleContent(string) {
            return text(string)
        }
        if let imageType {
            return readImage(from: pasteboard, type: imageType)
        }
        return nil
    }

    private func text(_ string: String) -> PasteboardContent? {
        let byteCount = string.utf8.count
        guard byteCount <= maxTextBytes else {
            Self.logger.debug("Skipped text of \(byteCount, privacy: .public) bytes (limit \(maxTextBytes, privacy: .public))")
            return nil
        }
        return .text(string)
    }

    /// The size is only known once the data is read; oversized data is dropped right away.
    private func readImage(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> PasteboardContent? {
        guard let data = pasteboard.data(forType: type) else { return nil }
        guard data.count <= maxImageBytes else {
            Self.logger.debug("Skipped image of \(data.count, privacy: .public) bytes (limit \(maxImageBytes, privacy: .public))")
            return nil
        }
        return .image(data: data, type: type)
    }

    /// Stops at the first non-whitespace scalar instead of trimming a potentially huge string.
    private static func hasVisibleContent(_ string: String) -> Bool {
        let whitespace = CharacterSet.whitespacesAndNewlines
        return string.unicodeScalars.contains { !whitespace.contains($0) }
    }
}
