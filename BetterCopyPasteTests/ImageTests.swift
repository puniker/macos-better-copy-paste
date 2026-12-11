import XCTest
@testable import BetterCopyPaste

final class ImageTests: XCTestCase {
    private var temporary: TemporaryStore!
    private var store: ClipStore { temporary.store }
    private var imageStore: ImageStore { temporary.imageStore }

    override func setUpWithError() throws {
        try super.setUpWithError()
        temporary = try TemporaryStore()
    }

    override func tearDown() {
        temporary.remove()
        temporary = nil
        super.tearDown()
    }

    private func url(_ relativePath: String) throws -> URL {
        try XCTUnwrap(imageStore.url(forRelativePath: relativePath))
    }

    // MARK: Ingest

    func testSmallImageIsStoredWithThumbnailAndDimensions() async throws {
        let data = TestImages.png(width: 50, height: 30)
        let stored = try await imageStore.ingest(data: data, type: "public.png")

        XCTAssertEqual(stored.pixelWidth, 50)
        XCTAssertEqual(stored.pixelHeight, 30)
        XCTAssertEqual(stored.byteSize, Int64(data.count))
        XCTAssertEqual(stored.hash, ImageStore.contentHash(of: data))
        XCTAssertEqual(stored.imagePath, "images/\(stored.hash).png")
        XCTAssertEqual(stored.thumbnailPath, "thumbs/\(stored.hash).png")
        XCTAssertEqual(try Data(contentsOf: url(stored.imagePath)), data)

        let thumbnail = try XCTUnwrap(TestImages.pixelSize(of: url(stored.thumbnailPath)))
        XCTAssertLessThanOrEqual(max(thumbnail.width, thumbnail.height), CGFloat(ImageStore.thumbnailMaxPixelSize))
        XCTAssertEqual(thumbnail.width / thumbnail.height, 50.0 / 30.0, accuracy: 0.1)
    }

    func testLargeImageThumbnailIsBoundedAndKeepsAspectRatio() async throws {
        let data = TestImages.png(width: 4000, height: 3000)
        let stored = try await imageStore.ingest(data: data, type: "public.png")

        XCTAssertEqual(stored.pixelWidth, 4000)
        XCTAssertEqual(stored.pixelHeight, 3000)
        let thumbnail = try XCTUnwrap(TestImages.pixelSize(of: url(stored.thumbnailPath)))
        XCTAssertEqual(max(thumbnail.width, thumbnail.height), CGFloat(ImageStore.thumbnailMaxPixelSize))
        XCTAssertEqual(thumbnail.width / thumbnail.height, 4.0 / 3.0, accuracy: 0.05)
    }

    func testInvalidDataIsRejected() async throws {
        do {
            _ = try await imageStore.ingest(data: Data("not an image".utf8), type: "public.png")
            XCTFail("Expected an error")
        } catch ImageStoreError.notAnImage {
            // Expected.
        }
        let images = temporary.directory.appendingPathComponent(ImageStore.imagesFolder)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: images.path)) ?? []
        XCTAssertTrue(files.isEmpty)
    }

    func testStoredItemCarriesImageMetadata() async throws {
        let item = try await temporary.insertImage(TestImages.png(width: 50, height: 30))
        let page = try await store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(page, [item])
        XCTAssertEqual(item.kind, .image)
        XCTAssertEqual(item.pixelWidth, 50)
        XCTAssertEqual(item.pixelHeight, 30)
        XCTAssertEqual(item.imageType, "public.png")
        let fullText = try await store.fullText(id: item.id)
        XCTAssertNil(fullText)
    }

    // MARK: Pipeline

    func testSameImageTwiceKeepsOneRowMovesItUpAndDoesNotRewriteFiles() async throws {
        let data = TestImages.png(width: 50, height: 30)
        let pipeline = CapturePipeline(store: store, imageStore: imageStore)
        pipeline.submit(CaptureRequest.stub(.image(data: data, type: .png)), historyLimit: 100)
        pipeline.submit(CaptureRequest.stub(.text("text")), historyLimit: 100)
        await pipeline.finish()

        var items = try await store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(items.map(\.kind), [.text, .image])
        let imagePath = try XCTUnwrap(items.last?.imagePath)
        let attributes = try FileManager.default.attributesOfItem(atPath: url(imagePath).path)
        let modified = try XCTUnwrap(attributes[.modificationDate] as? Date)
        try await Task.sleep(nanoseconds: 50_000_000)

        let second = CapturePipeline(store: store, imageStore: imageStore)
        second.submit(CaptureRequest.stub(.image(data: data, type: .png)), historyLimit: 100)
        await second.finish()

        items = try await store.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(items.map(\.kind), [.image, .text])
        XCTAssertEqual(items.count, 2)
        let after = try FileManager.default.attributesOfItem(atPath: url(imagePath).path)
        XCTAssertEqual(after[.modificationDate] as? Date, modified)
    }

    func testInvalidImageFromPipelineIsNotStored() async throws {
        let pipeline = CapturePipeline(store: store, imageStore: imageStore)
        pipeline.submit(
            CaptureRequest.stub(.image(data: Data("nope".utf8), type: .png)),
            historyLimit: 100
        )
        await pipeline.finish()
        let count = try await store.count()
        XCTAssertEqual(count, 0)
    }

    // MARK: File cleanup

    func testFilesAreDeletedWithTheirRows() async throws {
        var items: [ClipItem] = []
        for seed in 0..<5 {
            items.append(try await temporary.insertImage(TestImages.png(width: 20, height: 20, seed: seed)))
        }
        func exists(_ item: ClipItem) -> Bool {
            temporary.fileExists(item.imagePath) && temporary.fileExists(item.thumbnailPath)
        }
        XCTAssertTrue(items.allSatisfy(exists))
        XCTAssertEqual(Set(items.map(\.id)).count, 5)

        // delete
        try await store.delete(id: items[4].id)
        await imageStore.flush()
        XCTAssertFalse(temporary.fileExists(items[4].imagePath))
        XCTAssertFalse(temporary.fileExists(items[4].thumbnailPath))

        // trim keeps the 3 most recent of the remaining 4 unpinned
        let trimmed = try await store.trim(historyLimit: 3)
        await imageStore.flush()
        XCTAssertEqual(trimmed.paths.count, 2)
        XCTAssertFalse(exists(items[0]))
        XCTAssertTrue(exists(items[1]))

        // clearUnpinned keeps the pinned one
        try await store.setPinned(true, id: items[1].id)
        try await store.clearUnpinned()
        await imageStore.flush()
        XCTAssertTrue(exists(items[1]))
        XCTAssertFalse(exists(items[2]))
        XCTAssertFalse(exists(items[3]))

        // clearAll
        try await store.clearAll()
        await imageStore.flush()
        XCTAssertFalse(exists(items[1]))
    }

    func testHistoryLimitOnInsertDeletesTrimmedFiles() async throws {
        let first = try await temporary.insertImage(TestImages.png(width: 20, height: 20, seed: 1))
        try await temporary.insert(["text"])
        let insertion = try await store.insertText("newest", sourceBundleID: nil, historyLimit: 2)
        XCTAssertEqual(insertion.removedFiles.paths.sorted(), [first.imagePath, first.thumbnailPath].compactMap { $0 }.sorted())
        await imageStore.flush()
        XCTAssertFalse(temporary.fileExists(first.imagePath))
        XCTAssertFalse(temporary.fileExists(first.thumbnailPath))
    }

    func testSweepRemovesOnlyOrphans() async throws {
        let kept = try await temporary.insertImage(TestImages.png(width: 20, height: 20, seed: 1))
        let orphan = try await imageStore.ingest(data: TestImages.png(width: 20, height: 20, seed: 2), type: "public.png")
        let stray = temporary.directory.appendingPathComponent("thumbs/stray.png")
        try Data("x".utf8).write(to: stray)

        let known = try await store.allFilePaths()
        XCTAssertEqual(known, Set([kept.imagePath, kept.thumbnailPath].compactMap { $0 }))
        await imageStore.sweepOrphans(knownPaths: known, modifiedBefore: Date().addingTimeInterval(1))

        XCTAssertTrue(temporary.fileExists(kept.imagePath))
        XCTAssertTrue(temporary.fileExists(kept.thumbnailPath))
        XCTAssertFalse(temporary.fileExists(orphan.imagePath))
        XCTAssertFalse(temporary.fileExists(orphan.thumbnailPath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: stray.path))
    }

    func testSweepKeepsFilesNewerThanCutoff() async throws {
        let orphan = try await imageStore.ingest(data: TestImages.png(width: 20, height: 20), type: "public.png")
        await imageStore.sweepOrphans(knownPaths: [], modifiedBefore: Date().addingTimeInterval(-60))
        XCTAssertTrue(temporary.fileExists(orphan.imagePath))
    }

    func testPathsOutsideTheStoreAreRejected() {
        XCTAssertNil(imageStore.url(forRelativePath: "../outside.png"))
        XCTAssertNil(imageStore.url(forRelativePath: "images/../../outside.png"))
        XCTAssertNotNil(imageStore.url(forRelativePath: "images/a.png"))
    }

    // MARK: Search and schema

    func testSearchNeverReturnsImages() async throws {
        try await temporary.insertImage(TestImages.png(width: 20, height: 20))
        try await temporary.insert(["png 100%"])
        let fts = try await store.search(query: "png", offset: 0, limit: 10)
        let like = try await store.search(query: "%", offset: 0, limit: 10)
        XCTAssertEqual(fts.map(\.kind), [.text])
        XCTAssertEqual(like.map(\.kind), [.text])
    }

    func testMigrationFromV1KeepsExistingRows() async throws {
        let url = temporary.directory.appendingPathComponent("v1.sqlite")
        do {
            let database = try SQLiteDatabase(url: url)
            try Schema.migrate(database, upTo: 1)
            try database.run(
                """
                INSERT INTO clips (kind, text, preview, content_hash, pinned, created_at, updated_at)
                VALUES ('text', 'old entry', 'old entry', 'hash-1', 1, 10, 20)
                """
            )
        }

        let database = try SQLiteDatabase(url: url)
        let migrated = try ClipStore(database: database)
        XCTAssertEqual(try database.userVersion(), Schema.currentVersion)
        XCTAssertEqual(Schema.currentVersion, 3)

        let items = try await migrated.fetchPage(offset: 0, limit: 10)
        XCTAssertEqual(items.count, 1)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.preview, "old entry")
        XCTAssertTrue(item.isPinned)
        XCTAssertNil(item.pixelWidth)
        XCTAssertNil(item.imageType)
        let fts = try database.query("SELECT rowid FROM clips_fts WHERE clips_fts MATCH ?", ["old"]) { $0.int64(at: 0) }
        XCTAssertEqual(fts, [item.id])
    }
}
