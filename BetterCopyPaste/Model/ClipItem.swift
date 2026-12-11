import Foundation

/// Lightweight, display-oriented history entry.
///
/// It intentionally does not carry the full text: only the truncated `preview` lives in memory.
/// Use `ClipStore.fullText(id:)` to fetch the complete content on demand.
struct ClipItem: Identifiable, Hashable, Sendable {
    /// Maximum number of characters kept in `preview`.
    static let previewLength = 300

    let id: Int64
    let kind: ClipKind
    let preview: String
    let contentHash: String
    let isPinned: Bool
    let createdAt: Date
    let updatedAt: Date
    let sourceBundleID: String?
    /// Relative to the support directory; resolved by `ImageStore`.
    let imagePath: String?
    /// Relative to the support directory; resolved by `ImageStore`.
    let thumbnailPath: String?
    let byteSize: Int64?
    let pixelWidth: Int?
    let pixelHeight: Int?
    /// Uniform type identifier of the original image data, e.g. `public.png`.
    let imageType: String?

    /// Builds the preview stored for a text entry: trimmed of surrounding whitespace and newlines
    /// and truncated to `previewLength` characters.
    static func makePreview(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(previewLength))
    }

    /// `preview` prepared for a compact list row: every line trimmed and blank lines removed, so
    /// two visible lines always show content.
    var displayPreview: String {
        preview
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
