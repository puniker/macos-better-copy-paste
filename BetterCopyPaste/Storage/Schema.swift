import Foundation
import SQLite3
import os

enum SchemaError: Error, CustomStringConvertible {
    /// The database was written by a newer version of the app.
    case unsupportedVersion(found: Int, supported: Int)

    var description: String {
        switch self {
        case let .unsupportedVersion(found, supported):
            return "Database schema version \(found) is newer than the supported version \(supported)"
        }
    }
}

/// A schema step: plain SQL, or code for steps that depend on the SQLite build.
enum Migration: Sendable {
    case sql(String)
    case custom(@Sendable (SQLiteDatabase) throws -> Void)
}

/// Incremental schema migrations tracked with `PRAGMA user_version`.
///
/// Migration `n` (1-based) upgrades the database from version `n - 1` to `n`. Never edit a
/// shipped migration: append a new one instead.
enum Schema {
    private static let logger = Logger(subsystem: AppPaths.bundleIdentifier, category: "Schema")

    /// The FTS5 `trigram` tokenizer exists since SQLite 3.34.0.
    static let trigramMinimumVersion: Int32 = 3_034_000

    static let migrations: [Migration] = [
        .sql(
        // v1: clips table, ordering index and FTS5 external-content index over `text`.
        """
        CREATE TABLE clips (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            text TEXT,
            preview TEXT NOT NULL DEFAULT '',
            content_hash TEXT NOT NULL UNIQUE,
            pinned INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            source_bundle_id TEXT,
            image_path TEXT,
            thumbnail_path TEXT,
            byte_size INTEGER
        );

        CREATE INDEX clips_order_idx ON clips(pinned DESC, updated_at DESC);

        CREATE VIRTUAL TABLE clips_fts USING fts5(
            text,
            content='clips',
            content_rowid='id',
            tokenize='unicode61 remove_diacritics 2'
        );

        -- Keep the FTS index in sync. Rows without text (images) are never indexed.
        -- Only changes to `text` touch the index; pinning or bumping `updated_at` does not.
        CREATE TRIGGER clips_ai AFTER INSERT ON clips WHEN new.text IS NOT NULL BEGIN
            INSERT INTO clips_fts(rowid, text) VALUES (new.id, new.text);
        END;

        CREATE TRIGGER clips_ad AFTER DELETE ON clips WHEN old.text IS NOT NULL BEGIN
            INSERT INTO clips_fts(clips_fts, rowid, text) VALUES ('delete', old.id, old.text);
        END;

        CREATE TRIGGER clips_au AFTER UPDATE OF text ON clips BEGIN
            INSERT INTO clips_fts(clips_fts, rowid, text)
                SELECT 'delete', old.id, old.text WHERE old.text IS NOT NULL;
            INSERT INTO clips_fts(rowid, text)
                SELECT new.id, new.text WHERE new.text IS NOT NULL;
        END;
        """),
        // v2: image metadata. `image_path` / `thumbnail_path` hold paths relative to the
        // support directory, resolved by `ImageStore`.
        .sql("""
        ALTER TABLE clips ADD COLUMN pixel_width INTEGER;
        ALTER TABLE clips ADD COLUMN pixel_height INTEGER;
        ALTER TABLE clips ADD COLUMN image_type TEXT;
        """),
        // v3: trigram index for substring search (also CJK text, which `unicode61` keeps as one
        // token per run). Optional: skipped when the SQLite build lacks the tokenizer, and the
        // version is recorded anyway so the app keeps working with LIKE as fallback.
        .custom { database in try createTrigramIndexIfSupported(in: database) },
    ]

    static let trigramIndexSQL = """
        -- Leftovers of a damaged index would make the CREATE statements below fail.
        DROP TRIGGER IF EXISTS clips_trigram_ai;
        DROP TRIGGER IF EXISTS clips_trigram_ad;
        DROP TRIGGER IF EXISTS clips_trigram_au;

        CREATE VIRTUAL TABLE clips_trigram USING fts5(
            text,
            content='clips',
            content_rowid='id',
            tokenize='trigram'
        );

        CREATE TRIGGER clips_trigram_ai AFTER INSERT ON clips WHEN new.text IS NOT NULL BEGIN
            INSERT INTO clips_trigram(rowid, text) VALUES (new.id, new.text);
        END;

        CREATE TRIGGER clips_trigram_ad AFTER DELETE ON clips WHEN old.text IS NOT NULL BEGIN
            INSERT INTO clips_trigram(clips_trigram, rowid, text) VALUES ('delete', old.id, old.text);
        END;

        CREATE TRIGGER clips_trigram_au AFTER UPDATE OF text ON clips BEGIN
            INSERT INTO clips_trigram(clips_trigram, rowid, text)
                SELECT 'delete', old.id, old.text WHERE old.text IS NOT NULL;
            INSERT INTO clips_trigram(rowid, text)
                SELECT new.id, new.text WHERE new.text IS NOT NULL;
        END;

        -- Index the rows that already exist.
        INSERT INTO clips_trigram(clips_trigram) VALUES ('rebuild');
        """

    /// Creates the trigram index unless the SQLite build is too old or lacks the tokenizer.
    /// Runs inside a savepoint so a failure leaves no partial table or triggers behind.
    static func createTrigramIndexIfSupported(in database: SQLiteDatabase) throws {
        let version = sqlite3_libversion_number()
        guard version >= trigramMinimumVersion else {
            logger.info("SQLite \(version, privacy: .public) has no trigram tokenizer; substring search uses LIKE")
            return
        }
        do {
            try database.transaction {
                try database.execute(trigramIndexSQL)
            }
        } catch let error as SQLiteError {
            // Typically "no such tokenizer: trigram". Never block the app on an optional index.
            logger.error("Trigram index not created: \(String(describing: error), privacy: .public)")
        }
    }

    /// Recreates the trigram index if it is missing although the schema is at v3 or later (it
    /// was skipped on an older SQLite, or was damaged). Cheap when it exists. Returns whether
    /// the index is available.
    static func repairTrigramIndexIfNeeded(in database: SQLiteDatabase) throws -> Bool {
        if try hasTrigramIndex(in: database) { return true }
        guard try database.userVersion() >= 3 else { return false }
        logger.info("Trigram index missing; recreating it")
        try createTrigramIndexIfSupported(in: database)
        return try hasTrigramIndex(in: database)
    }

    /// Whether the trigram index exists in `database`.
    static func hasTrigramIndex(in database: SQLiteDatabase) throws -> Bool {
        try !database.query(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'clips_trigram'"
        ) { _ in true }.isEmpty
    }

    static var currentVersion: Int { migrations.count }

    /// Applies every pending migration up to `targetVersion` (default: all), each one in its
    /// own transaction.
    static func migrate(_ database: SQLiteDatabase, upTo targetVersion: Int = currentVersion) throws {
        let version = try database.userVersion()
        guard version <= currentVersion else {
            throw SchemaError.unsupportedVersion(found: version, supported: currentVersion)
        }
        for (index, migration) in migrations.enumerated() where index >= version && index < targetVersion {
            try database.transaction {
                switch migration {
                case let .sql(sql):
                    try database.execute(sql)
                case let .custom(body):
                    try body(database)
                }
                try database.setUserVersion(index + 1)
            }
        }
    }
}
