import Combine
import Foundation

/// User preferences backed by `UserDefaults`, the single source of truth.
///
/// The defaults store is injectable so tests can use an isolated suite. Setters notify SwiftUI
/// through `objectWillChange`; other components observe individual keys with the `observe…`
/// methods, which return tokens that stop observing when released.
final class Preferences: ObservableObject {
    static let defaultHistoryLimit = 200
    static let historyLimitRange = 10...5000
    static let defaultMaxImageMB = 10
    static let maxImageMBRange = 1...100
    static let defaultExcludedBundleIDs = [
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.apple.keychainaccess",
        "com.apple.Passwords",
    ]

    /// Defaults keys. Keys observed with KVO must match the accessor names in the
    /// `UserDefaults` extension at the end of this file.
    private enum Key {
        static let historyLimit = "historyLimit"
        static let maxImageMB = "maxImageMB"
        static let showMenuBarIcon = "showMenuBarIcon"
        static let keepHistory = "keepHistory"
        static let excludedBundleIDs = "excludedBundleIDs"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.historyLimit: Self.defaultHistoryLimit,
            Key.maxImageMB: Self.defaultMaxImageMB,
            Key.showMenuBarIcon: true,
            Key.keepHistory: true,
            Key.excludedBundleIDs: Self.defaultExcludedBundleIDs,
        ])
    }

    // MARK: History

    /// Maximum number of unpinned entries kept in the history, clamped to `historyLimitRange`.
    var historyLimit: Int {
        get { Self.clamp(defaults.integer(forKey: Key.historyLimit), to: Self.historyLimitRange) }
        set { set(Self.clamp(newValue, to: Self.historyLimitRange), forKey: Key.historyLimit) }
    }

    /// Whether the history survives a restart. When `false`, everything (pinned entries
    /// included) is deleted at launch.
    var keepHistory: Bool {
        get { defaults.bool(forKey: Key.keepHistory) }
        set { set(newValue, forKey: Key.keepHistory) }
    }

    // MARK: Images

    /// Maximum image size in megabytes, clamped to `maxImageMBRange`.
    var maxImageMB: Int {
        get { Self.clamp(defaults.integer(forKey: Key.maxImageMB), to: Self.maxImageMBRange) }
        set { set(Self.clamp(newValue, to: Self.maxImageMBRange), forKey: Key.maxImageMB) }
    }

    /// `maxImageMB` in bytes: larger images (size of the pasteboard data) are not captured.
    var maxImageBytes: Int {
        maxImageMB * 1024 * 1024
    }

    static var defaultMaxImageBytes: Int {
        defaultMaxImageMB * 1024 * 1024
    }

    // MARK: Menu bar

    /// Whether the menu bar icon is shown.
    var showMenuBarIcon: Bool {
        get { defaults.bool(forKey: Key.showMenuBarIcon) }
        set { set(newValue, forKey: Key.showMenuBarIcon) }
    }

    // MARK: Excluded apps

    /// Bundle identifiers of apps whose copies are never captured, in the order they were added.
    var excludedBundleIDs: [String] {
        get { defaults.stringArray(forKey: Key.excludedBundleIDs) ?? [] }
        set { set(Self.deduplicated(newValue), forKey: Key.excludedBundleIDs) }
    }

    /// Lowercased exclusions, for case-insensitive matching.
    var excludedBundleIDSet: Set<String> {
        Set(excludedBundleIDs.map { $0.lowercased() })
    }

    /// Adds identifiers not already present (compared case-insensitively).
    func addExcludedBundleIDs(_ bundleIDs: [String]) {
        excludedBundleIDs += bundleIDs
    }

    /// Removes identifiers, compared case-insensitively.
    func removeExcludedBundleIDs(_ bundleIDs: some Sequence<String>) {
        let removed = Set(bundleIDs.map { $0.lowercased() })
        excludedBundleIDs = excludedBundleIDs.filter { !removed.contains($0.lowercased()) }
    }

    func restoreDefaultExclusions() {
        excludedBundleIDs = Self.defaultExcludedBundleIDs
    }

    // MARK: Observation

    func observeShowMenuBarIcon(_ handler: @escaping @Sendable (Bool) -> Void) -> NSKeyValueObservation {
        defaults.observe(\.showMenuBarIcon, options: [.new]) { defaults, _ in
            handler(defaults.showMenuBarIcon)
        }
    }

    /// Calls `handler` whenever the stored image size limit changes, on the thread that changed it.
    func observeMaxImageMB(_ handler: @escaping @Sendable () -> Void) -> NSKeyValueObservation {
        defaults.observe(\.maxImageMB, options: [.new]) { _, _ in handler() }
    }

    // MARK: Helpers

    private func set(_ value: Any, forKey key: String) {
        objectWillChange.send()
        defaults.set(value, forKey: key)
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// Trims identifiers and drops empty ones and case-insensitive duplicates, keeping order.
    private static func deduplicated(_ bundleIDs: [String]) -> [String] {
        var seen: Set<String> = []
        return bundleIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

private extension UserDefaults {
    // KVO-compliant accessors: `UserDefaults` emits KVO notifications per key, so each
    // property name must equal its defaults key.

    @objc dynamic var showMenuBarIcon: Bool {
        bool(forKey: "showMenuBarIcon")
    }

    @objc dynamic var maxImageMB: Int {
        integer(forKey: "maxImageMB")
    }
}
