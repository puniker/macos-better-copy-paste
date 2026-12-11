import XCTest
@testable import BetterCopyPaste

/// Deleted text must not remain in the database files (main file, WAL or shared memory).
final class SecureDeleteTests: XCTestCase {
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

    /// Several KB, so the text spills into overflow pages.
    private func secretText() -> (marker: String, text: String) {
        let marker = "SECRET-\(UUID().uuidString)"
        let text = (0..<200).map { "\(marker) line \($0)" }.joined(separator: "\n")
        return (marker, text)
    }

    /// A long made-up word: the FTS index stores it as a term, so its tail ends up in the
    /// index pages (the start may be shared with the previous term).
    private func uniqueWord() -> (word: String, tail: String) {
        let word = "zq" + String((0..<30).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! })
        return (word, String(word.suffix(20)))
    }

    private func databaseFilesContain(_ marker: String) throws -> Bool {
        let needle = Data(marker.utf8)
        let base = temporary.directory.appendingPathComponent("history.sqlite").path
        for path in [base, base + "-wal", base + "-shm"] where FileManager.default.fileExists(atPath: path) {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            if data.range(of: needle) != nil { return true }
        }
        return false
    }

    func testDeletedEntryLeavesNoTrace() async throws {
        let secret = secretText()
        let item = try await temporary.insert([secret.text])[0]
        try await temporary.insert(["unrelated"])
        XCTAssertTrue(try databaseFilesContain(secret.marker), "Sanity check: the marker is on disk before deleting")

        try await temporary.store.delete(id: item.id)
        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 5))

        XCTAssertFalse(try databaseFilesContain(secret.marker))
        let found = try await temporary.store.search(query: "SECRET", offset: 0, limit: 10)
        XCTAssertTrue(found.isEmpty)
    }

    func testClearAllLeavesNoTrace() async throws {
        let secret = secretText()
        let item = try await temporary.insert([secret.text, "other"])[0]
        try await temporary.store.setPinned(true, id: item.id)
        XCTAssertTrue(try databaseFilesContain(secret.marker))

        try await temporary.store.clearAll()
        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 5))

        XCTAssertFalse(try databaseFilesContain(secret.marker))
    }

    func testIndexedTermsDisappearOnlyAfterMaintenance() async throws {
        let unique = uniqueWord()
        let item = try await temporary.insert(["before \(unique.word) after"])[0]
        try await temporary.insert(["unrelated"])

        try await temporary.store.delete(id: item.id)
        XCTAssertTrue(try databaseFilesContain(unique.tail), "The FTS term stays until the index is compacted")

        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 5))
        XCTAssertFalse(try databaseFilesContain(unique.tail))
    }

    func testDeletionAlsoScrubsTheTrigramIndex() async throws {
        XCTAssertTrue(temporary.store.isTrigramAvailable)
        let secret = secretText()
        let item = try await temporary.insert([secret.text])[0]
        try await temporary.store.delete(id: item.id)
        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 5))

        let rows = try temporary.database.query(
            "SELECT rowid FROM clips_trigram WHERE clips_trigram MATCH ?", ["\"SECRET-\""]
        ) { $0.int64(at: 0) }
        XCTAssertTrue(rows.isEmpty)
        XCTAssertFalse(try databaseFilesContain(secret.marker))
    }
}

/// Deferred FTS compaction after deletions.
@MainActor
final class MaintenanceTests: XCTestCase {
    func testConsecutiveDeletionsShareOneMaintenanceRun() async throws {
        let temporary = try TemporaryStore(maintenanceDelay: 0.2)
        defer { temporary.remove() }
        let word = "zq" + String((0..<30).map { _ in "abcdefghijklmnopqrstuvwxyz".randomElement()! })
        let items = try await temporary.insert(["one \(word)", "two", "three"])

        try await temporary.store.delete(id: items[0].id)
        try await temporary.store.delete(id: items[1].id)

        try await waitUntil(timeout: 5) { try await temporary.store.maintenanceRunCount() == 1 }
        try await Task.sleep(nanoseconds: 500_000_000)
        let runs = try await temporary.store.maintenanceRunCount()
        XCTAssertEqual(runs, 1)

        // The queued merge steps finish shortly after; then the term is gone from disk.
        let base = temporary.directory.appendingPathComponent("history.sqlite").path
        let tail = Data(word.suffix(20).utf8)
        await waitUntil(timeout: 5) {
            [base, base + "-wal"].allSatisfy { path in
                FileManager.default.contents(atPath: path)?.range(of: tail) == nil
            }
        }
    }

    func testFlushWithNothingPendingDoesNothing() async throws {
        let temporary = try TemporaryStore()
        defer { temporary.remove() }
        try await temporary.insert(["kept"])

        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 1))
        let runs = try await temporary.store.maintenanceRunCount()
        XCTAssertEqual(runs, 0)
    }

    func testFlushRunsScheduledMaintenanceOnce() async throws {
        let temporary = try TemporaryStore()
        defer { temporary.remove() }
        let item = try await temporary.insert(["gone"])[0]
        try await temporary.store.delete(id: item.id)

        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 5))
        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 5))
        let runs = try await temporary.store.maintenanceRunCount()
        XCTAssertEqual(runs, 1, "The scheduled run was replaced by the flush, and the second flush had nothing to do")
    }

    func testEntryPushedOutByTheLimitLeavesNoTraceAfterFlush() async throws {
        let temporary = try TemporaryStore()
        defer { temporary.remove() }
        let limit = 5
        let marker = "SECRET-\(UUID().uuidString)"
        let secret = (0..<200).map { "\(marker) line \($0)" }.joined(separator: "\n")
        try await temporary.store.insertText(secret, sourceBundleID: nil, historyLimit: limit)
        for index in 0..<limit {
            temporary.clock.advance(by: 1)
            try await temporary.store.insertText("newer \(index)", sourceBundleID: nil, historyLimit: limit)
        }
        let count = try await temporary.store.count()
        XCTAssertEqual(count, limit)

        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 5))
        let runs = try await temporary.store.maintenanceRunCount()
        XCTAssertEqual(runs, 1)

        let base = temporary.directory.appendingPathComponent("history.sqlite").path
        for path in [base, base + "-wal", base + "-shm"] {
            let data = FileManager.default.contents(atPath: path) ?? Data()
            XCTAssertNil(data.range(of: Data(marker.utf8)), path)
        }
    }

    func testInsertionWithoutTrimSchedulesNoMaintenance() async throws {
        let temporary = try TemporaryStore()
        defer { temporary.remove() }
        try await temporary.store.insertText("first", sourceBundleID: nil, historyLimit: 5)
        try await temporary.store.insertText("second", sourceBundleID: nil, historyLimit: 5)

        XCTAssertTrue(temporary.store.flushPendingMaintenance(timeout: 1))
        let runs = try await temporary.store.maintenanceRunCount()
        XCTAssertEqual(runs, 0)
    }
}
