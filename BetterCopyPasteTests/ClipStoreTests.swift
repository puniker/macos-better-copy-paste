import XCTest
@testable import BetterCopyPaste

final class ClipStoreTests: XCTestCase {
    private var directory: URL!
    private var databaseURL: URL!
    private var database: SQLiteDatabase!
    private var clock: TestClock!
    private var store: ClipStore!

    private let largeLimit = 1_000

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("BetterCopyPasteTests-\(UUID().uuidString)", isDirectory: true)
        databaseURL = directory.appendingPathComponent("history.sqlite")
        clock = TestClock()
        database = try SQLiteDatabase(url: databaseURL)
        let clock = clock!
        store = try ClipStore(database: database, now: { clock.now })
    }

    override func tearDownWithError() throws {
        store = nil
        database = nil
        clock = nil
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    // MARK: Helpers

    /// Advances the clock one second and inserts `text`.
    @discardableResult
    private func insert(_ text: String, limit: Int? = nil) async throws -> ClipItem {
        clock.advance(by: 1)
        return try await store.insertText(text, sourceBundleID: "com.example.source", historyLimit: limit ?? largeLimit).item
    }

    private func allItems() async throws -> [ClipItem] {
        try await store.fetchPage(offset: 0, limit: 10_000)
    }

    private func ftsMatches(_ query: String) throws -> [Int64] {
        try database.query("SELECT rowid FROM clips_fts WHERE clips_fts MATCH ?", [query]) { $0.int64(at: 0) }
    }

    // MARK: Insert

    func testInsertedTextAppearsFirstWithTruncatedPreview() async throws {
        try await insert("first")
        let longText = "  \n" + String(repeating: "x", count: 400) + "\n\t "
        let inserted = try await insert(longText)

        let items = try await allItems()
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items.first?.id, inserted.id)
        XCTAssertEqual(inserted.kind, .text)
        XCTAssertEqual(inserted.preview, String(repeating: "x", count: ClipItem.previewLength))
        XCTAssertEqual(inserted.byteSize, Int64(longText.utf8.count))
        XCTAssertEqual(inserted.sourceBundleID, "com.example.source")
        XCTAssertFalse(inserted.isPinned)
        XCTAssertEqual(inserted.createdAt, clock.now)
        XCTAssertEqual(inserted.updatedAt, clock.now)
    }

    func testDuplicateTextBumpsExistingEntry() async throws {
        let first = try await insert("A")
        try await insert("B")
        let again = try await insert("A")

        let count = try await store.count()
        XCTAssertEqual(count, 2)
        XCTAssertEqual(again.id, first.id)
        XCTAssertEqual(again.contentHash, first.contentHash)
        XCTAssertEqual(again.createdAt, first.createdAt)
        XCTAssertEqual(again.updatedAt, clock.now)
        XCTAssertGreaterThan(again.updatedAt, first.updatedAt)

        let items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["A", "B"])
    }

    func testDuplicateKeepsPinnedState() async throws {
        let item = try await insert("A")
        try await store.setPinned(true, id: item.id)
        let again = try await insert("A")
        XCTAssertTrue(again.isPinned)
    }

    func testSameInstantInsertsStillSortNewestFirst() async throws {
        // Clock frozen: every insert happens at the same instant.
        for text in ["A", "B", "C"] {
            try await store.insertText(text, sourceBundleID: nil, historyLimit: largeLimit)
        }
        try await store.insertText("A", sourceBundleID: nil, historyLimit: largeLimit)

        let items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["A", "C", "B"])
        XCTAssertTrue(zip(items, items.dropFirst()).allSatisfy { $0.updatedAt > $1.updatedAt })
    }

    // MARK: Limit

    func testInsertEnforcesLimitOnUnpinnedOnly() async throws {
        let pinnedA = try await insert("pinned A")
        let pinnedB = try await insert("pinned B")
        try await store.setPinned(true, id: pinnedA.id)
        try await store.setPinned(true, id: pinnedB.id)
        for index in 1...5 {
            try await insert("unpinned \(index)")
        }

        try await insert("unpinned 6", limit: 3)

        let items = try await allItems()
        XCTAssertEqual(items.filter(\.isPinned).map(\.id).sorted(), [pinnedA.id, pinnedB.id].sorted())
        XCTAssertEqual(items.filter { !$0.isPinned }.map(\.preview), ["unpinned 6", "unpinned 5", "unpinned 4"])
        let count = try await store.count()
        XCTAssertEqual(count, 5)
    }

    func testInsertReportsFilesOfTrimmedRows() async throws {
        // An older unpinned image row, inserted directly until image capture exists.
        try database.run(
            """
            INSERT INTO clips (kind, preview, content_hash, created_at, updated_at, image_path, thumbnail_path)
            VALUES ('image', '', 'image:abc', 1, 1, 'images/abc.png', 'thumbnails/abc.png')
            """
        )
        try await insert("keep")

        clock.advance(by: 1)
        let insertion = try await store.insertText("newest", sourceBundleID: nil, historyLimit: 2)

        XCTAssertEqual(insertion.item.preview, "newest")
        XCTAssertEqual(insertion.removedFiles.paths, ["images/abc.png", "thumbnails/abc.png"])
        let items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["newest", "keep"])
    }

    func testTouchMovesEntryToTopWithoutDuplicating() async throws {
        let a = try await insert("A")
        try await insert("B")

        let notification = expectation(forNotification: ClipStore.didChangeNotification, object: store)
        clock.advance(by: 1)
        try await store.touch(id: a.id)
        await fulfillment(of: [notification], timeout: 2)

        let items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["A", "B"])
        XCTAssertEqual(items.first?.updatedAt, clock.now)
        XCTAssertEqual(items.first?.createdAt, a.createdAt)
        XCTAssertEqual(items.first?.isPinned, false)
    }

    func testTouchKeepsPinnedState() async throws {
        let a = try await insert("A")
        try await store.setPinned(true, id: a.id)
        try await insert("B")
        try await store.touch(id: a.id)
        let items = try await allItems()
        XCTAssertEqual(items.first?.id, a.id)
        XCTAssertEqual(items.first?.isPinned, true)
    }

    func testTrimAndClearUnpinnedRespectPinned() async throws {
        var inserted: [ClipItem] = []
        for index in 1...6 {
            inserted.append(try await insert("item \(index)"))
        }
        // Pin the two oldest entries.
        try await store.setPinned(true, id: inserted[0].id)
        try await store.setPinned(true, id: inserted[1].id)

        let removed = try await store.trim(historyLimit: 2)
        XCTAssertTrue(removed.isEmpty)

        var items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["item 2", "item 1", "item 6", "item 5"])

        try await store.clearUnpinned()
        items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["item 2", "item 1"])
        XCTAssertTrue(items.allSatisfy(\.isPinned))

        try await store.clearAll()
        let count = try await store.count()
        XCTAssertEqual(count, 0)
    }

    // MARK: Paging

    func testPaginationReturnsDisjointOrderedPagesWithPinnedFirst() async throws {
        var inserted: [ClipItem] = []
        for index in 0..<25 {
            inserted.append(try await insert("item \(index)"))
        }
        let pinnedIndexes = [0, 10, 20]
        for index in pinnedIndexes {
            try await store.setPinned(true, id: inserted[index].id)
        }

        let first = try await store.fetchPage(offset: 0, limit: 10)
        let second = try await store.fetchPage(offset: 10, limit: 10)
        let third = try await store.fetchPage(offset: 20, limit: 10)
        let beyond = try await store.fetchPage(offset: 30, limit: 10)

        XCTAssertEqual([first.count, second.count, third.count, beyond.count], [10, 10, 5, 0])

        let pinnedIDs = Set(pinnedIndexes.map { inserted[$0].id })
        let expected = pinnedIndexes.reversed().map { inserted[$0].id }
            + inserted.reversed().map(\.id).filter { !pinnedIDs.contains($0) }
        let paged = (first + second + third).map(\.id)
        XCTAssertEqual(paged, expected)
        XCTAssertEqual(Set(paged).count, 25)
        XCTAssertTrue(first.prefix(3).allSatisfy(\.isPinned))
    }

    // MARK: Delete and pin

    func testDeleteAndPinning() async throws {
        let a = try await insert("A")
        let b = try await insert("B")
        try await insert("C")

        try await store.setPinned(true, id: a.id)
        var items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["A", "C", "B"])
        XCTAssertEqual(items.first?.updatedAt, a.updatedAt)
        XCTAssertEqual(items.first?.isPinned, true)

        try await store.setPinned(false, id: a.id)
        items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["C", "B", "A"])
        XCTAssertEqual(items.last?.updatedAt, a.updatedAt)

        let removed = try await store.delete(id: b.id)
        XCTAssertTrue(removed.isEmpty)
        items = try await allItems()
        XCTAssertEqual(items.map(\.preview), ["C", "A"])

        // Deleting or pinning a missing entry is a no-op.
        try await store.delete(id: 9_999)
        try await store.setPinned(true, id: 9_999)
        let count = try await store.count()
        XCTAssertEqual(count, 2)
    }

    func testFullTextReturnsCompleteContent() async throws {
        let text = String(repeating: "Línea con acentos y emoji 🙂\n", count: 500)
        let item = try await insert(text)

        let fullText = try await store.fullText(id: item.id)
        XCTAssertEqual(fullText, text)
        XCTAssertLessThan(item.preview.count, text.count)
        let missing = try await store.fullText(id: 9_999)
        XCTAssertNil(missing)
    }

    // MARK: Notifications

    func testMutationsPostDidChangeNotification() async throws {
        let notification = expectation(forNotification: ClipStore.didChangeNotification, object: store)
        try await insert("A")
        await fulfillment(of: [notification], timeout: 2)
    }

    // MARK: Schema

    func testFullTextSearchIndexTracksInsertsAndDeletes() async throws {
        let fox = try await insert("The quick brown fox")
        let song = try await insert("Canción de verano")

        XCTAssertEqual(try ftsMatches("fox"), [fox.id])
        // `remove_diacritics 2` makes accents irrelevant.
        XCTAssertEqual(try ftsMatches("cancion"), [song.id])

        // Bumping and pinning do not touch the index.
        try await insert("The quick brown fox")
        try await store.setPinned(true, id: fox.id)
        XCTAssertEqual(try ftsMatches("fox"), [fox.id])

        try await store.delete(id: fox.id)
        XCTAssertEqual(try ftsMatches("fox"), [])

        try await store.clearAll()
        XCTAssertEqual(try ftsMatches("cancion"), [])
    }

    func testReopeningDatabaseKeepsSchemaVersionAndData() async throws {
        try await insert("persisted")
        store = nil
        database = nil

        for _ in 0..<2 {
            let reopened = try SQLiteDatabase(url: databaseURL)
            let reopenedStore = try ClipStore(database: reopened)
            XCTAssertEqual(try reopened.userVersion(), Schema.currentVersion)
            let count = try await reopenedStore.count()
            XCTAssertEqual(count, 1)
        }
    }

    func testNewerSchemaVersionIsRejected() throws {
        let other = try SQLiteDatabase.inMemory()
        try other.setUserVersion(Schema.currentVersion + 1)
        XCTAssertThrowsError(try ClipStore(database: other))
    }

    func testTransactionRollsBackOnError() throws {
        struct Failure: Error {}
        let memory = try SQLiteDatabase.inMemory()
        try memory.execute("CREATE TABLE t (value INTEGER)")

        XCTAssertThrowsError(try memory.transaction {
            try memory.run("INSERT INTO t (value) VALUES (?)", [1])
            throw Failure()
        })

        let rows = try memory.query("SELECT COUNT(*) FROM t") { $0.int(at: 0) }
        XCTAssertEqual(rows, [0])
    }
}
