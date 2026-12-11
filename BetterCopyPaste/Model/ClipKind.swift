import Foundation

/// Kind of a history entry. The raw value is persisted in the `clips.kind` column.
enum ClipKind: String, Sendable {
    case text
    case image
}
