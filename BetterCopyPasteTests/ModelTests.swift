import XCTest
@testable import BetterCopyPaste

final class ModelTests: XCTestCase {
    func testDisplayPreviewDropsBlankLinesAndTrimsLines() {
        let item = ClipItem(
            id: 1, kind: .text, preview: "first  \n\n\n   second\n \t \nthird",
            contentHash: "", isPinned: false, createdAt: Date(), updatedAt: Date(),
            sourceBundleID: nil, imagePath: nil, thumbnailPath: nil, byteSize: nil,
            pixelWidth: nil, pixelHeight: nil, imageType: nil
        )
        XCTAssertEqual(item.displayPreview, "first\nsecond\nthird")
    }

    func testPreferencesDefaultsAndMenuBarIconObservation() {
        let suiteName = "BetterCopyPasteTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            return XCTFail("Could not create defaults suite")
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let preferences = Preferences(defaults: defaults)
        XCTAssertEqual(preferences.historyLimit, Preferences.defaultHistoryLimit)
        XCTAssertTrue(preferences.showMenuBarIcon)

        let observed = Recorder<Bool>()
        let observation = preferences.observeShowMenuBarIcon { observed.append($0) }
        preferences.showMenuBarIcon = false
        preferences.showMenuBarIcon = true
        observation.invalidate()
        preferences.showMenuBarIcon = false

        XCTAssertEqual(observed.values, [false, true])
    }
}
