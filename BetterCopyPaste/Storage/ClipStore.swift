import CryptoKit
import Foundation
import os

/// Files referenced by rows that were deleted from the database.
///
/// Paths are returned exactly as stored in `image_path` / `thumbnail_path`; the image storage
/// is responsible for resolving and deleting them. Always empty for text-only entries.
struct RemovedFiles: Equatable, Sendable {
    var paths: [String] = []

    var isEmpty: Bool { paths.isEmpty }

    static let none = RemovedFiles()
}

/// Result of inserting content: the stored entry plus the files of any rows the history limit
/// removed in the same transaction.
struct ClipInsertion: Sendable {
    let item: ClipItem
    let removedFiles: RemovedFiles
}

enum ClipStoreError: Error {
    case itemNotFound(id: Int64)
}

/// Persistent clipboard history backed by SQLite.
///
/// `@unchecked Sendable` is sound because the only mutable state is the SQLite connection, and
/// every access to it is funneled through the private serial `queue`. The public API is async
/// so callers never block the main thread.
final class ClipStore: @unchecked Sendable {
    /// Posted on the main thread after any mutation that changed the history.
    static let didChangeNotification = Notification.Name("com.puniker.bettercopypaste.ClipStore.didChange")

    private let database: SQLiteDatabase
    private let now: @Sendable () -> Date
    private let onFilesRemoved: (@Sendable (RemovedFiles) -> Void)?
    private let queue = DispatchQueue(label: "com.puniker.bettercopypaste.db", qos: .utility)
    private let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "ClipStore")

    /// Whether the trigram index exists (SQLite 3.34+ with the tokenizer). Without it,
    /// substring search falls back to `LIKE`.
    let isTrigramAvailable: Bool

    static let defaultMaintenanceDelay: TimeInterval = 3
    /// Pages written per incremental merge step: about 15–25 ms each on a history of 5000
    /// texts of 1–4 KB, so captures and queries interleave between steps.
    static let mergeStepPages = 500
    private static let maximumMergeSteps = 10_000

    private let maintenanceDelay: TimeInterval
    // Maintenance state, only touched on `queue`.
    private var scheduledMaintenance: DispatchWorkItem?
    /// Incremented when maintenance starts or is flushed; queued merge steps of an older run stop.
    private var maintenanceGeneration = 0
    private var isMaintenanceRunning = false
    private var maintenanceRuns = 0

    /// Columns needed to build a `ClipItem`, in the order read by `makeItem(from:)`.
    private static let itemColumnNames = [
        "id", "kind", "preview", "content_hash", "pinned", "created_at", "updated_at",
        "source_bundle_id", "image_path", "thumbnail_path", "byte_size",
        "pixel_width", "pixel_height", "image_type",
    ]

    private static let itemColumns = itemColumns(qualifiedBy: nil)

    private static func itemColumns(qualifiedBy table: String?) -> String {
        itemColumnNames.map { column in table.map { "\($0).\(column)" } ?? column }.joined(separator: ", ")
    }

    private static let historyOrder = "pinned DESC, updated_at DESC, id DESC"

    /// Wraps `database` and applies pending schema migrations synchronously.
    ///
    /// - Parameter onFilesRemoved: Called on the database queue right after commit, before the
    ///   mutating method returns, with the files of every deleted row, whatever the reason:
    ///   delete, clear, trim or the history limit applied by an insert. Centralizing it here
    ///   means no deletion path can leak image files.
    /// - Parameter maintenanceDelay: Quiet time after the last deletion before the FTS indexes
    ///   are compacted (see `scheduleMaintenance()`).
    init(
        database: SQLiteDatabase,
        now: @escaping @Sendable () -> Date = { Date() },
        maintenanceDelay: TimeInterval = ClipStore.defaultMaintenanceDelay,
        onFilesRemoved: (@Sendable (RemovedFiles) -> Void)? = nil
    ) throws {
        self.database = database
        self.now = now
        self.maintenanceDelay = maintenanceDelay
        self.onFilesRemoved = onFilesRemoved
        try Schema.migrate(database)
        isTrigramAvailable = try Schema.repairTrigramIndexIfNeeded(in: database)
    }

    /// Opens the production database off the main thread.
    static func openDefault(onFilesRemoved: (@Sendable (RemovedFiles) -> Void)? = nil) async throws -> ClipStore {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    try ClipStore(database: SQLiteDatabase(url: AppPaths.databaseURL()), onFilesRemoved: onFilesRemoved)
                })
            }
        }
    }

    // MARK: - Mutations

    /// Inserts `text`, or bumps the existing entry with the same content to the top (keeping its
    /// pinned state and creation date). Then trims the unpinned history to `historyLimit`.
    @discardableResult
    func insertText(_ text: String, sourceBundleID: String?, historyLimit: Int) async throws -> ClipInsertion {
        let clip = NewClip(
            kind: .text,
            text: text,
            preview: ClipItem.makePreview(from: text),
            hash: Self.contentHash(kind: .text, data: Data(text.utf8)),
            byteSize: Int64(text.utf8.count)
        )
        return try await insert(clip, sourceBundleID: sourceBundleID, historyLimit: historyLimit)
    }

    /// Inserts an image whose files `ImageStore` already wrote, or bumps the existing entry with
    /// the same hash. Then trims the unpinned history to `historyLimit`.
    @discardableResult
    func insertImage(_ image: StoredImage, sourceBundleID: String?, historyLimit: Int) async throws -> ClipInsertion {
        let clip = NewClip(
            kind: .image,
            text: nil,
            preview: "",
            hash: image.hash,
            byteSize: image.byteSize,
            imagePath: image.imagePath,
            thumbnailPath: image.thumbnailPath,
            pixelWidth: image.pixelWidth,
            pixelHeight: image.pixelHeight,
            imageType: image.type
        )
        return try await insert(clip, sourceBundleID: sourceBundleID, historyLimit: historyLimit)
    }

    /// Row values for a new entry.
    private struct NewClip: Sendable {
        let kind: ClipKind
        let text: String?
        let preview: String
        let hash: String
        let byteSize: Int64?
        var imagePath: String?
        var thumbnailPath: String?
        var pixelWidth: Int?
        var pixelHeight: Int?
        var imageType: String?
    }

    private func insert(_ clip: NewClip, sourceBundleID: String?, historyLimit: Int) async throws -> ClipInsertion {
        let insertion = try await perform { store, database in
            let result = try database.transaction { () throws -> (insertion: ClipInsertion, trimmedRows: Int) in
                let timestamp = try store.nextTimestamp(in: database)
                let existingID = try Self.itemID(forContentHash: clip.hash, in: database)

                let id: Int64
                if let existingID {
                    // Images re-ingested because their files were missing may come with new paths.
                    try database.run(
                        """
                        UPDATE clips SET updated_at = ?, source_bundle_id = ?,
                            image_path = COALESCE(?, image_path), thumbnail_path = COALESCE(?, thumbnail_path)
                        WHERE id = ?
                        """,
                        [timestamp, sourceBundleID, clip.imagePath, clip.thumbnailPath, existingID]
                    )
                    id = existingID
                } else {
                    try database.run(
                        """
                        INSERT INTO clips (kind, text, preview, content_hash, pinned, created_at, updated_at,
                                           source_bundle_id, image_path, thumbnail_path, byte_size,
                                           pixel_width, pixel_height, image_type)
                        VALUES (?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        [
                            clip.kind.rawValue, clip.text, clip.preview, clip.hash, timestamp, timestamp,
                            sourceBundleID, clip.imagePath, clip.thumbnailPath, clip.byteSize,
                            clip.pixelWidth, clip.pixelHeight, clip.imageType,
                        ]
                    )
                    id = database.lastInsertRowID
                }

                // The new entry has the newest timestamp, so it survives any limit >= 1.
                let trimmed = try Self.trimUnpinned(in: database, historyLimit: historyLimit)

                guard let item = try Self.fetchItem(id: id, in: database) else {
                    throw ClipStoreError.itemNotFound(id: id)
                }
                return (ClipInsertion(item: item, removedFiles: trimmed.files), trimmed.rowCount)
            }
            store.reportRemoved(result.insertion.removedFiles)
            // Rows pushed out by the history limit get the same deferred FTS compaction as
            // explicit deletions, which ends with a WAL checkpoint; `secure_delete` already
            // zeroed the rows. No checkpoint here, and nothing at all when nothing was trimmed,
            // so a normal copy costs nothing extra.
            if result.trimmedRows > 0 {
                store.scheduleMaintenance()
            }
            return result.insertion
        }
        postDidChange()
        return insertion
    }

    /// ID of the entry with `contentHash`, if any.
    func itemID(forContentHash contentHash: String) async throws -> Int64? {
        try await perform { _, database in
            try Self.itemID(forContentHash: contentHash, in: database)
        }
    }

    private static func itemID(forContentHash contentHash: String, in database: SQLiteDatabase) throws -> Int64? {
        try database.query("SELECT id FROM clips WHERE content_hash = ?", [contentHash]) { $0.int64(at: 0) }.first
    }

    /// Entry with `contentHash`, if any.
    func item(forContentHash contentHash: String) async throws -> ClipItem? {
        try await perform { _, database in
            try database.query("SELECT \(Self.itemColumns) FROM clips WHERE content_hash = ?", [contentHash]) {
                Self.makeItem(from: $0)
            }.first ?? nil
        }
    }

    /// Moves an entry to the top of its section by refreshing `updated_at`. Keeps `pinned`.
    func touch(id: Int64) async throws {
        let changed = try await perform { store, database in
            try database.transaction { () throws -> Bool in
                let timestamp = try store.nextTimestamp(in: database)
                try database.run("UPDATE clips SET updated_at = ? WHERE id = ?", [timestamp, id])
                return database.changes > 0
            }
        }
        if changed { postDidChange() }
    }

    /// Deletes the oldest unpinned entries so that at most `historyLimit` remain.
    /// Pinned entries never count towards the limit and are never removed.
    @discardableResult
    func trim(historyLimit: Int) async throws -> RemovedFiles {
        let removed = try await perform { store, database in
            let removed = try database.transaction {
                try Self.trimUnpinned(in: database, historyLimit: historyLimit)
            }
            store.finishDeletion(removed, in: database)
            return removed
        }
        if removed.rowCount > 0 { postDidChange() }
        return removed.files
    }

    @discardableResult
    func delete(id: Int64) async throws -> RemovedFiles {
        try await deleteRows(where: "id = ?", [id])
    }

    /// Pins or unpins an entry without changing its `updated_at`.
    func setPinned(_ pinned: Bool, id: Int64) async throws {
        let changed = try await perform { _, database in
            try database.run("UPDATE clips SET pinned = ? WHERE id = ? AND pinned <> ?", [pinned, id, pinned])
            return database.changes > 0
        }
        if changed { postDidChange() }
    }

    /// Deletes every unpinned entry.
    @discardableResult
    func clearUnpinned() async throws -> RemovedFiles {
        try await deleteRows(where: "pinned = 0")
    }

    /// Deletes every entry, pinned included.
    @discardableResult
    func clearAll() async throws -> RemovedFiles {
        try await deleteRows(where: "1")
    }

    // MARK: - Queries

    /// Returns a page of entries ordered pinned first, then most recent first.
    /// The full text is not loaded.
    func fetchPage(offset: Int, limit: Int) async throws -> [ClipItem] {
        try await perform { _, database in
            try database.query(
                """
                SELECT \(Self.itemColumns) FROM clips
                ORDER BY \(Self.historyOrder)
                LIMIT ? OFFSET ?
                """,
                [max(limit, 0), max(offset, 0)]
            ) { Self.makeItem(from: $0) }
            .compactMap { $0 }
        }
    }

    /// Text entries matching `query`, pinned first and then most recent first. Images never match.
    ///
    /// The query is split on whitespace and every term must match (AND), all in one SELECT so
    /// paging is plain LIMIT/OFFSET without duplicates. Per term:
    /// - only symbols (the tokenizers ignore them): `LIKE '%term%'`;
    /// - 3 or more characters: word prefix in `clips_fts` (case and accent insensitive) OR
    ///   substring in `clips_trigram` (case insensitive); `LIKE` replaces the trigram part when
    ///   the index is unavailable;
    /// - 1 or 2 characters: word prefix, plus `LIKE` when the term contains scripts written
    ///   without spaces (Han, Hiragana, Katakana, Hangul, Thai), which `unicode61` indexes as a
    ///   single long token.
    /// FTS phrases are quoted, so operators typed by the user match literally; if FTS still
    /// rejects a term, that term falls back to `LIKE`. Returns `[]` for an empty query.
    func search(query: String, offset: Int, limit: Int) async throws -> [ClipItem] {
        let terms = Self.searchTokens(in: query)
        guard !terms.isEmpty else { return [] }
        let paging: [any SQLiteBindable] = [max(limit, 0), max(offset, 0)]
        let useTrigram = isTrigramAvailable

        return try await perform { _, database in
            do {
                return try Self.search(terms, likeOnly: [], useTrigram: useTrigram, paging: paging, in: database)
            } catch is SQLiteError {
                // FTS errors must never reach the UI: find the rejected terms and use LIKE for them.
                let likeOnly = Set(terms.indices.filter { index in
                    !Self.ftsAccepts(terms[index], useTrigram: useTrigram, in: database)
                })
                return try Self.search(
                    terms, likeOnly: likeOnly.isEmpty ? Set(terms.indices) : likeOnly,
                    useTrigram: useTrigram, paging: paging, in: database
                )
            }
        }
    }

    private static func search(
        _ terms: [String],
        likeOnly: Set<Int>,
        useTrigram: Bool,
        paging: [any SQLiteBindable],
        in database: SQLiteDatabase
    ) throws -> [ClipItem] {
        var conditions: [String] = []
        var arguments: [any SQLiteBindable] = []
        for (index, term) in terms.enumerated() {
            let predicate = searchPredicate(for: term, useFTS: !likeOnly.contains(index), useTrigram: useTrigram)
            conditions.append(predicate.sql)
            arguments += predicate.arguments
        }
        return try database.query(
            """
            SELECT \(itemColumns(qualifiedBy: "c")) FROM clips c
            WHERE c.kind = 'text' AND \(conditions.joined(separator: " AND "))
            ORDER BY c.pinned DESC, c.updated_at DESC, c.id DESC
            LIMIT ? OFFSET ?
            """,
            arguments + paging
        ) { makeItem(from: $0) }
        .compactMap { $0 }
    }

    /// SQL condition on `clips c` and its arguments for one search term.
    static func searchPredicate(
        for term: String,
        useFTS: Bool,
        useTrigram: Bool
    ) -> (sql: String, arguments: [any SQLiteBindable]) {
        let like = "c.text LIKE ? ESCAPE '\\'"
        let likeArgument = likePattern(for: term)
        guard useFTS, containsAlphanumeric(term) else {
            return (like, [likeArgument])
        }
        let prefix = "c.id IN (SELECT rowid FROM clips_fts WHERE clips_fts MATCH ?)"
        let prefixArgument = ftsQuery(for: [term])
        if term.unicodeScalars.count >= 3 {
            guard useTrigram else {
                return ("(\(prefix) OR \(like))", [prefixArgument, likeArgument])
            }
            let substring = "c.id IN (SELECT rowid FROM clips_trigram WHERE clips_trigram MATCH ?)"
            return ("(\(prefix) OR \(substring))", [prefixArgument, ftsPhrase(term)])
        }
        if containsUnspacedScript(term) {
            return ("(\(prefix) OR \(like))", [prefixArgument, likeArgument])
        }
        return (prefix, [prefixArgument])
    }

    /// Whether both FTS indexes accept `term` as a quoted phrase.
    private static func ftsAccepts(_ term: String, useTrigram: Bool, in database: SQLiteDatabase) -> Bool {
        do {
            _ = try database.query(
                "SELECT rowid FROM clips_fts WHERE clips_fts MATCH ? LIMIT 1", [ftsQuery(for: [term])]
            ) { _ in () }
            if useTrigram {
                _ = try database.query(
                    "SELECT rowid FROM clips_trigram WHERE clips_trigram MATCH ? LIMIT 1", [ftsPhrase(term)]
                ) { _ in () }
            }
            return true
        } catch {
            return false
        }
    }

    static func searchTokens(in query: String) -> [String] {
        query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    }

    /// `"tok1"* "tok2"*` with embedded quotes doubled.
    static func ftsQuery(for tokens: [String]) -> String {
        tokens.map { ftsPhrase($0) + "*" }.joined(separator: " ")
    }

    /// `"token"` with embedded quotes doubled: matched literally, never as FTS5 syntax.
    static func ftsPhrase(_ token: String) -> String {
        "\"\(token.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    /// `%token%` with `\`, `%` and `_` escaped for `LIKE ... ESCAPE '\'`.
    static func likePattern(for token: String) -> String {
        let escaped = token
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        return "%\(escaped)%"
    }

    private static func containsAlphanumeric(_ token: String) -> Bool {
        token.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    /// Scripts written without spaces between words.
    static func containsUnspacedScript(_ token: String) -> Bool {
        token.range(
            of: "[\\p{Han}\\p{Hiragana}\\p{Katakana}\\p{Hangul}\\p{Thai}]",
            options: .regularExpression
        ) != nil
    }

    func count() async throws -> Int {
        try await perform { _, database in
            try database.query("SELECT COUNT(*) FROM clips") { $0.int(at: 0) }.first ?? 0
        }
    }

    /// Every image and thumbnail path referenced by the history, for the orphan sweep.
    func allFilePaths() async throws -> Set<String> {
        try await perform { _, database in
            let paths = try Self.filePaths(
                "SELECT image_path, thumbnail_path FROM clips WHERE image_path IS NOT NULL OR thumbnail_path IS NOT NULL",
                [],
                in: database
            )
            return Set(paths.paths)
        }
    }

    /// Full text of a text entry, or `nil` if the entry does not exist or has no text.
    func fullText(id: Int64) async throws -> String? {
        try await perform { _, database in
            try database.query("SELECT text FROM clips WHERE id = ?", [id]) { $0.string(at: 0) }
                .first ?? nil
        }
    }

    // MARK: - Private helpers

    /// Runs `work` on the serial database queue.
    private func perform<T: Sendable>(
        _ work: @escaping @Sendable (ClipStore, SQLiteDatabase) throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try work(self, self.database) })
            }
        }
    }

    /// Must run on the database queue, before the mutating call returns. File deletion is
    /// queued on `ImageStore`'s serial queue from here, so it is ordered before any later ingest
    /// of the same image: re-copying an image right after deleting it can never have its fresh
    /// files removed by a deletion queued late.
    private func reportRemoved(_ files: RemovedFiles) {
        guard !files.isEmpty else { return }
        onFilesRemoved?(files)
    }

    /// After an explicit deletion (delete, clear, trim): reports the files, empties the WAL and
    /// schedules the FTS compaction. Runs on the database queue, outside the transaction.
    private func finishDeletion(_ removed: (rowCount: Int, files: RemovedFiles), in database: SQLiteDatabase) {
        reportRemoved(removed.files)
        guard removed.rowCount > 0 else { return }
        // Copies the pages (already zeroed by `secure_delete`) into the database and empties the
        // WAL, which would otherwise still hold the deleted content.
        checkpoint()
        scheduleMaintenance()
    }

    // MARK: - FTS maintenance

    /// FTS5 deletions only add tombstones: the deleted terms stay in the old index segments
    /// until those are merged. Compacting both indexes takes ~70 ms (`clips_fts`) and ~300 ms
    /// (`clips_trigram`) on a history of 5000 texts, too long to block the queue on every
    /// deletion, so it runs `maintenanceDelay` after the last deletion (consecutive deletions
    /// share one run), as bounded `merge` steps queued separately. Must run on `queue`.
    private func scheduleMaintenance() {
        scheduledMaintenance?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.startMaintenance() }
        scheduledMaintenance = work
        queue.asyncAfter(deadline: .now() + maintenanceDelay, execute: work)
    }

    private func startMaintenance() {
        scheduledMaintenance = nil
        maintenanceGeneration += 1
        maintenanceRuns += 1
        isMaintenanceRunning = true
        mergeStep(tables: maintenanceTables, steps: 0, generation: maintenanceGeneration)
    }

    private var maintenanceTables: [String] {
        isTrigramAvailable ? ["clips_fts", "clips_trigram"] : ["clips_fts"]
    }

    /// One bounded merge step, then the next one is queued behind whatever else is waiting.
    private func mergeStep(tables: [String], steps: Int, generation: Int) {
        guard generation == maintenanceGeneration else { return }
        guard let table = tables.first else {
            checkpoint()
            isMaintenanceRunning = false
            return
        }
        let isDone = mergeOrFinish(table)
        let remaining = isDone || steps >= Self.maximumMergeSteps ? Array(tables.dropFirst()) : tables
        let nextSteps = remaining.count == tables.count ? steps + 1 : 0
        queue.async { [weak self] in
            self?.mergeStep(tables: remaining, steps: nextSteps, generation: generation)
        }
    }

    /// Runs one `('merge', -N)` step on `table` and returns whether the index is fully merged.
    /// A negative N merges whatever segments exist, so the large old segment holding deleted
    /// terms is eventually rewritten (a positive N only merges small segments and leaves those
    /// terms on disk). A step with nothing left to merge changes a single row (the structure
    /// record), which is how completion is detected.
    private func merge(_ table: String) throws -> Bool {
        let before = database.totalChanges
        try database.execute("INSERT INTO \(table)(\(table), rank) VALUES('merge', -\(Self.mergeStepPages))")
        return database.totalChanges - before <= 1
    }

    /// `merge(_:)`, treating an error as the end of the work on that index.
    private func mergeOrFinish(_ table: String) -> Bool {
        do {
            return try merge(table)
        } catch {
            logger.error("Could not merge \(table, privacy: .public): \(String(describing: error), privacy: .public)")
            return true
        }
    }

    private func checkpoint() {
        do {
            try database.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        } catch {
            logger.error("Could not checkpoint the WAL: \(String(describing: error), privacy: .public)")
        }
    }

    /// Runs any scheduled or unfinished maintenance right away, synchronously on the database
    /// queue, and waits at most `timeout`. For app termination. Returns `false` if it did not
    /// finish in time (it is then abandoned with the process). Never call it from the
    /// database queue; the queue never waits for the caller, so this cannot deadlock.
    @discardableResult
    func flushPendingMaintenance(timeout: TimeInterval) -> Bool {
        let done = DispatchSemaphore(value: 0)
        queue.async { [self] in
            if scheduledMaintenance != nil || isMaintenanceRunning {
                scheduledMaintenance?.cancel()
                scheduledMaintenance = nil
                // Supersedes any merge steps still queued.
                maintenanceGeneration += 1
                maintenanceRuns += 1
                for table in maintenanceTables {
                    var steps = 0
                    while !mergeOrFinish(table), steps < Self.maximumMergeSteps {
                        steps += 1
                    }
                }
                checkpoint()
                isMaintenanceRunning = false
            }
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success else {
            logger.error("FTS maintenance did not finish within \(timeout, privacy: .public) s; abandoned")
            return false
        }
        return true
    }

    /// Number of maintenance runs started so far (scheduled or flushed). For tests.
    func maintenanceRunCount() async throws -> Int {
        try await perform { store, _ in store.maintenanceRuns }
    }

    private func postDidChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
        }
    }

    /// Current time as Unix seconds, forced to be strictly greater than any stored `updated_at`
    /// so the entry just copied or bumped always sorts first, even within the same millisecond.
    private func nextTimestamp(in database: SQLiteDatabase) throws -> Double {
        let current = now().timeIntervalSince1970
        let latest = try database.query("SELECT MAX(updated_at) FROM clips") { statement in
            statement.isNull(at: 0) ? nil : statement.double(at: 0)
        }.first ?? nil
        guard let latest, current <= latest else { return current }
        return latest + 0.001
    }

    private func deleteRows(where condition: String, _ arguments: [any SQLiteBindable] = []) async throws -> RemovedFiles {
        let removed = try await perform { store, database in
            let removed = try database.transaction { () throws -> (rowCount: Int, files: RemovedFiles) in
                let files = try Self.filePaths(
                    "SELECT image_path, thumbnail_path FROM clips WHERE \(condition)", arguments, in: database
                )
                try database.run("DELETE FROM clips WHERE \(condition)", arguments)
                return (database.changes, files)
            }
            store.finishDeletion(removed, in: database)
            return removed
        }
        if removed.rowCount > 0 { postDidChange() }
        return removed.files
    }

    private static func trimUnpinned(
        in database: SQLiteDatabase,
        historyLimit: Int
    ) throws -> (rowCount: Int, files: RemovedFiles) {
        // A limit below 1 would delete the entry being inserted; use `clearUnpinned()` for that.
        let limit = max(historyLimit, 1)
        let excess = """
            SELECT id FROM clips WHERE pinned = 0
            ORDER BY updated_at DESC, id DESC
            LIMIT -1 OFFSET ?
            """
        let files = try filePaths(
            "SELECT image_path, thumbnail_path FROM clips WHERE id IN (\(excess))", [limit], in: database
        )
        try database.run("DELETE FROM clips WHERE id IN (\(excess))", [limit])
        return (database.changes, files)
    }

    private static func filePaths(
        _ sql: String,
        _ arguments: [any SQLiteBindable],
        in database: SQLiteDatabase
    ) throws -> RemovedFiles {
        let paths = try database.query(sql, arguments) { statement in
            [statement.string(at: 0), statement.string(at: 1)].compactMap { $0 }
        }
        return RemovedFiles(paths: paths.flatMap { $0 })
    }

    private static func fetchItem(id: Int64, in database: SQLiteDatabase) throws -> ClipItem? {
        try database.query("SELECT \(itemColumns) FROM clips WHERE id = ?", [id]) { makeItem(from: $0) }
            .first ?? nil
    }

    /// Builds an item from a row selected with `itemColumns`. Returns `nil` for unknown kinds.
    private static func makeItem(from row: SQLiteStatement) -> ClipItem? {
        guard let kind = row.string(at: 1).flatMap(ClipKind.init(rawValue:)) else { return nil }
        return ClipItem(
            id: row.int64(at: 0),
            kind: kind,
            preview: row.string(at: 2) ?? "",
            contentHash: row.string(at: 3) ?? "",
            isPinned: row.bool(at: 4),
            createdAt: Date(timeIntervalSince1970: row.double(at: 5)),
            updatedAt: Date(timeIntervalSince1970: row.double(at: 6)),
            sourceBundleID: row.string(at: 7),
            imagePath: row.string(at: 8),
            thumbnailPath: row.string(at: 9),
            byteSize: row.optionalInt64(at: 10),
            pixelWidth: row.optionalInt(at: 11),
            pixelHeight: row.optionalInt(at: 12),
            imageType: row.string(at: 13)
        )
    }

    /// SHA-256 of the content prefixed by its kind, so text and image hashes never collide.
    static func contentHash(kind: ClipKind, data: Data) -> String {
        var hasher = SHA256()
        hasher.update(data: Data("\(kind.rawValue):".utf8))
        hasher.update(data: data)
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
