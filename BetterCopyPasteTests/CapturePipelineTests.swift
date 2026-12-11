import AppKit
import XCTest
@testable import BetterCopyPaste

final class CapturePipelineTests: XCTestCase {
    private var temporary: TemporaryStore!
    private var pasteboard: NSPasteboard!

    override func setUpWithError() throws {
        try super.setUpWithError()
        temporary = try TemporaryStore()
        pasteboard = NSPasteboard(name: NSPasteboard.Name("BetterCopyPasteTests-\(UUID().uuidString)"))
    }

    override func tearDown() {
        pasteboard.releaseGlobally()
        pasteboard = nil
        temporary.remove()
        temporary = nil
        super.tearDown()
    }

    func testClipsAreStoredSequentiallyInCaptureOrder() async throws {
        let pipeline = CapturePipeline(store: temporary.store, imageStore: temporary.imageStore)
        for text in ["one", "two", "three", "two"] {
            pipeline.submit(.stub(.text(text), sourceBundleID: "com.example.app"), historyLimit: 100)
        }
        await pipeline.finish()

        let items = try await temporary.store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(items.map(\.preview), ["two", "three", "one"])
        XCTAssertTrue(items.allSatisfy { $0.sourceBundleID == "com.example.app" })
    }

    func testHistoryLimitTravelsWithEachClip() async throws {
        let pipeline = CapturePipeline(store: temporary.store, imageStore: temporary.imageStore)
        for text in ["a", "b", "c"] {
            pipeline.submit(.stub(.text(text)), historyLimit: 2)
        }
        await pipeline.finish()

        let count = try await temporary.store.count()
        XCTAssertEqual(count, 2)
    }

    func testReadsThePasteboardInTheBackground() async throws {
        pasteboard.clearContents()
        pasteboard.setString("from the pasteboard", forType: .string)
        let pipeline = CapturePipeline(store: temporary.store, imageStore: temporary.imageStore)
        pipeline.submit(
            CaptureRequest(pasteboard: pasteboard, changeCount: pasteboard.changeCount, sourceBundleID: nil, reader: PasteboardReader()),
            historyLimit: 100
        )
        await pipeline.finish()

        let items = try await temporary.store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(items.map(\.preview), ["from the pasteboard"])
    }

    func testChangeDuringReadIsDropped() async throws {
        pasteboard.clearContents()
        pasteboard.setString("older", forType: .string)
        let pipeline = CapturePipeline(store: temporary.store, imageStore: temporary.imageStore)
        pipeline.submit(
            CaptureRequest(
                pasteboard: pasteboard,
                changeCount: pasteboard.changeCount,
                sourceBundleID: nil,
                reader: ChangingReader(content: .text("older"))
            ),
            historyLimit: 100
        )
        await pipeline.finish()

        let count = try await temporary.store.count()
        XCTAssertEqual(count, 0, "Data read across a newer change must not be stored")
    }

    @MainActor
    func testImageCopiedAgainRightAfterDeletionKeepsItsFiles() async throws {
        let data = TestImages.png(width: 30, height: 30, seed: 3)
        let pipeline = CapturePipeline(store: temporary.store, imageStore: temporary.imageStore)
        pipeline.submit(.stub(.image(data: data, type: .png)), historyLimit: 100)
        try await waitUntil { try await self.temporary.store.count() == 1 }
        let firstPage = try await temporary.store.fetchPage(offset: 0, limit: 1)
        let first = try XCTUnwrap(firstPage.first)

        try await temporary.store.delete(id: first.id)
        pipeline.submit(.stub(.image(data: data, type: .png)), historyLimit: 100)
        await pipeline.finish()
        await temporary.imageStore.flush()

        let items = try await temporary.store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(items.count, 1)
        XCTAssertTrue(temporary.fileExists(items.first?.imagePath))
        XCTAssertTrue(temporary.fileExists(items.first?.thumbnailPath))
    }

    @MainActor
    func testDuplicateImageRewritesMissingFiles() async throws {
        let data = TestImages.png(width: 30, height: 30, seed: 4)
        let pipeline = CapturePipeline(store: temporary.store, imageStore: temporary.imageStore)
        pipeline.submit(.stub(.image(data: data, type: .png)), historyLimit: 100)
        try await waitUntil { try await self.temporary.store.count() == 1 }
        let page = try await temporary.store.fetchPage(offset: 0, limit: 1)
        let item = try XCTUnwrap(page.first)
        for path in [item.imagePath, item.thumbnailPath] {
            let url = try XCTUnwrap(path.flatMap(temporary.imageStore.url(forRelativePath:)))
            try FileManager.default.removeItem(at: url)
        }

        pipeline.submit(.stub(.image(data: data, type: .png)), historyLimit: 100)
        await pipeline.finish()

        let items = try await temporary.store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(items.map(\.id), [item.id])
        XCTAssertTrue(temporary.fileExists(items.first?.imagePath))
        XCTAssertTrue(temporary.fileExists(items.first?.thumbnailPath))
    }
}
