import Foundation

/// Hard limits applied when capturing pasteboard content.
enum CaptureLimits {
    /// Larger texts (measured in UTF-8 bytes) are not captured.
    static let maxTextBytes = 5 * 1024 * 1024
}
