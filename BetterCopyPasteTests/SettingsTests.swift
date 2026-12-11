import XCTest
@testable import BetterCopyPaste

final class PreferencesTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!
    private var preferences: Preferences!

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "BetterCopyPasteTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        preferences = Preferences(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        preferences = nil
        defaults = nil
        super.tearDown()
    }

    func testDefaults() {
        XCTAssertEqual(preferences.historyLimit, 200)
        XCTAssertEqual(preferences.maxImageMB, 10)
        XCTAssertEqual(preferences.maxImageBytes, 10 * 1024 * 1024)
        XCTAssertTrue(preferences.keepHistory)
        XCTAssertTrue(preferences.showMenuBarIcon)
        XCTAssertEqual(preferences.excludedBundleIDs, [
            "com.1password.1password",
            "com.agilebits.onepassword7",
            "com.apple.keychainaccess",
            "com.apple.Passwords",
        ])
    }

    func testHistoryLimitIsClamped() {
        preferences.historyLimit = 3
        XCTAssertEqual(preferences.historyLimit, 10)
        preferences.historyLimit = 99_999
        XCTAssertEqual(preferences.historyLimit, 5000)
        preferences.historyLimit = 750
        XCTAssertEqual(preferences.historyLimit, 750)
        // Out-of-range values written by other means are clamped when read.
        defaults.set(-5, forKey: "historyLimit")
        XCTAssertEqual(preferences.historyLimit, 10)
    }

    func testImageLimitIsClampedAndConvertedToBytes() {
        preferences.maxImageMB = 0
        XCTAssertEqual(preferences.maxImageMB, 1)
        preferences.maxImageMB = 500
        XCTAssertEqual(preferences.maxImageMB, 100)
        preferences.maxImageMB = 25
        XCTAssertEqual(preferences.maxImageBytes, 25 * 1024 * 1024)
    }

    func testExclusionsAddRemoveAndDeduplicateCaseInsensitively() {
        preferences.excludedBundleIDs = []
        preferences.addExcludedBundleIDs(["com.example.One", "com.example.one", " com.example.two ", ""])
        XCTAssertEqual(preferences.excludedBundleIDs, ["com.example.One", "com.example.two"])

        preferences.addExcludedBundleIDs(["COM.EXAMPLE.TWO", "com.example.three"])
        XCTAssertEqual(preferences.excludedBundleIDs, ["com.example.One", "com.example.two", "com.example.three"])
        XCTAssertEqual(preferences.excludedBundleIDSet, ["com.example.one", "com.example.two", "com.example.three"])

        preferences.removeExcludedBundleIDs(["COM.example.one"])
        XCTAssertEqual(preferences.excludedBundleIDs, ["com.example.two", "com.example.three"])

        preferences.restoreDefaultExclusions()
        XCTAssertEqual(preferences.excludedBundleIDs, Preferences.defaultExcludedBundleIDs)
    }

    func testObservedImageLimitNotifiesChanges() {
        let imageChanges = Recorder<Int>()
        let observation = preferences.observeMaxImageMB { imageChanges.append(1) }

        preferences.maxImageMB = 5
        preferences.historyLimit = 50

        XCTAssertEqual(imageChanges.values.count, 1)
        observation.invalidate()
    }
}

final class LaunchTasksTests: XCTestCase {
    private var temporary: TemporaryStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        temporary = try TemporaryStore()
    }

    override func tearDown() {
        temporary.remove()
        temporary = nil
        super.tearDown()
    }

    private func insertPinnedAndUnpinned() async throws {
        let items = try await temporary.insert(["pinned", "unpinned"])
        try await temporary.store.setPinned(true, id: items[0].id)
    }

    func testKeepHistoryOffClearsEverythingIncludingPinned() async throws {
        try await insertPinnedAndUnpinned()
        let image = try await temporary.insertImage(TestImages.png(width: 10, height: 10))
        try await temporary.store.setPinned(true, id: image.id)

        try await LaunchTasks.prepareHistory(store: temporary.store, keepHistory: false, historyLimit: 200)

        let count = try await temporary.store.count()
        XCTAssertEqual(count, 0)
        await temporary.imageStore.flush()
        XCTAssertFalse(temporary.fileExists(image.imagePath))
    }

    func testKeepHistoryOnKeepsEverything() async throws {
        try await insertPinnedAndUnpinned()
        try await LaunchTasks.prepareHistory(store: temporary.store, keepHistory: true, historyLimit: 200)
        let count = try await temporary.store.count()
        XCTAssertEqual(count, 2)
    }

    func testKeepHistoryOnAppliesALoweredLimit() async throws {
        let pinned = try await temporary.insert(["pinned"])[0]
        try await temporary.store.setPinned(true, id: pinned.id)
        let unpinned = try await temporary.insert((0..<15).map { "entry \($0)" })

        try await LaunchTasks.prepareHistory(store: temporary.store, keepHistory: true, historyLimit: 10)

        let items = try await temporary.store.fetchPage(offset: 0, limit: 100)
        XCTAssertEqual(items.count, 11, "10 unpinned plus the pinned entry")
        XCTAssertTrue(items.contains { $0.id == pinned.id })
        XCTAssertEqual(Array(items.dropFirst().map(\.id)), unpinned.suffix(10).reversed().map(\.id))
    }
}

final class LocalizationTests: XCTestCase {
    private static let catalogURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("BetterCopyPaste/Resources/Localizable.xcstrings")

    func testCatalogHasCompleteSpanishTranslations() throws {
        let data = try Data(contentsOf: Self.catalogURL)
        let catalog = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(catalog["sourceLanguage"] as? String, "en")
        let strings = try XCTUnwrap(catalog["strings"] as? [String: [String: Any]])
        XCTAssertFalse(strings.isEmpty)

        for (key, entry) in strings {
            let localizations = entry["localizations"] as? [String: Any]
            let spanish = (localizations?["es"] as? [String: Any])?["stringUnit"] as? [String: Any]
            XCTAssertEqual(spanish?["state"] as? String, "translated", "Missing Spanish for \(key)")
            XCTAssertFalse((spanish?["value"] as? String ?? "").isEmpty, "Empty Spanish for \(key)")
            XCTAssertNotEqual(entry["extractionState"] as? String, "stale", "Stale key \(key)")
        }
    }

    func testCompiledSpanishStringsAreInTheAppBundle() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "es", ofType: "lproj"), "es.lproj missing")
        let spanish = try XCTUnwrap(Bundle(path: path))
        func localized(_ key: String) -> String {
            spanish.localizedString(forKey: key, value: "<missing>", table: nil)
        }
        XCTAssertEqual(localized("Search"), "Buscar")
        XCTAssertEqual(localized("No clipboard history yet"), "Todavía no hay historial")
        XCTAssertEqual(localized("Clear History…"), "Borrar historial…")
        XCTAssertEqual(localized("Keep history after restart"), "Conservar el historial al reiniciar")
        XCTAssertEqual(localized("Version %@ (%@)"), "Versión %@ (%@)")
    }
}
