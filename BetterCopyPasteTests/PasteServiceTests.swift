import AppKit
import XCTest
@testable import BetterCopyPaste

@MainActor
final class PasteServiceTests: XCTestCase {
    private var temporary: TemporaryStore!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        try await super.setUp()
        temporary = try TemporaryStore()
        pasteboard = NSPasteboard(name: NSPasteboard.Name("BetterCopyPasteTests-\(UUID().uuidString)"))
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        pasteboard = nil
        temporary.remove()
        temporary = nil
        try await super.tearDown()
    }

    func testCopyWritesFullTextIgnoresOwnChangeAndMovesEntryToTop() async throws {
        let longText = String(repeating: "full text ", count: 100)
        let items = try await temporary.insert([longText, "other"])
        let monitor = PasteboardMonitor(pasteboard: pasteboard)
        var captured: [CaptureRequest] = []
        monitor.onCapture = { captured.append($0) }
        let service = PasteService(store: temporary.store, imageStore: temporary.imageStore, monitor: monitor, pasteboard: pasteboard)

        try await service.copy(items[0])

        XCTAssertEqual(pasteboard.string(forType: .string), longText)
        monitor.poll()
        XCTAssertTrue(captured.isEmpty, "The app's own write must not be captured")

        let page = try await temporary.store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(page.map(\.id), [items[0].id, items[1].id])
        let count = try await temporary.store.count()
        XCTAssertEqual(count, 2)
    }

    func testCopyImageWritesOriginalBytesAndOffersTIFF() async throws {
        let data = TestImages.png(width: 40, height: 20)
        let image = try await temporary.insertImage(data)
        try await temporary.insert(["newer text"])
        let monitor = PasteboardMonitor(pasteboard: pasteboard)
        var captured: [CaptureRequest] = []
        monitor.onCapture = { captured.append($0) }
        let service = PasteService(store: temporary.store, imageStore: temporary.imageStore, monitor: monitor, pasteboard: pasteboard)

        try await service.copy(image)

        XCTAssertEqual(pasteboard.types?.first, .png)
        XCTAssertEqual(pasteboard.data(forType: .png), data)
        let tiff = try XCTUnwrap(pasteboard.data(forType: .tiff))
        XCTAssertEqual(NSImage(data: tiff)?.representations.first?.pixelsWide, 40)
        monitor.poll()
        XCTAssertTrue(captured.isEmpty)
        let first = try await temporary.store.fetchPage(offset: 0, limit: 1).first
        XCTAssertEqual(first?.id, image.id)
    }

    func testAccessibilityPromptKeyMatchesSystemConstant() {
        XCTAssertEqual(PasteService.accessibilityPromptKey, kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String)
    }

    func testCopyOfMissingEntryThrowsAndLeavesPasteboardUntouched() async throws {
        pasteboard.clearContents()
        pasteboard.setString("unchanged", forType: .string)
        let item = try await temporary.insert(["gone"])[0]
        try await temporary.store.delete(id: item.id)
        let service = PasteService(store: temporary.store, imageStore: temporary.imageStore, monitor: nil, pasteboard: pasteboard)

        do {
            try await service.copy(item)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(pasteboard.string(forType: .string), "unchanged")
        }
    }

    func testCopyOfImageWithMissingOriginalDeletesTheEntry() async throws {
        pasteboard.clearContents()
        pasteboard.setString("unchanged", forType: .string)
        let image = try await temporary.insertImage(TestImages.png(width: 12, height: 12))
        let url = try XCTUnwrap(image.imagePath.flatMap(temporary.imageStore.url(forRelativePath:)))
        try FileManager.default.removeItem(at: url)
        let service = PasteService(store: temporary.store, imageStore: temporary.imageStore, monitor: nil, pasteboard: pasteboard)

        do {
            try await service.copy(image)
            XCTFail("Expected an error")
        } catch PasteServiceError.imageFileMissing(let id) {
            XCTAssertEqual(id, image.id)
        }
        XCTAssertEqual(pasteboard.string(forType: .string), "unchanged")
        let count = try await temporary.store.count()
        XCTAssertEqual(count, 0)
        await temporary.imageStore.flush()
        XCTAssertFalse(temporary.fileExists(image.thumbnailPath))
    }
}
