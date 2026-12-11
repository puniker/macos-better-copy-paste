import Foundation
import SQLite3

/// Errors raised by `SQLiteDatabase` and `SQLiteStatement`, carrying the SQLite result code and
/// the message reported by `sqlite3_errmsg`.
enum SQLiteError: Error, CustomStringConvertible {
    case open(code: Int32, message: String)
    case prepare(code: Int32, message: String, sql: String)
    case bind(code: Int32, message: String, index: Int32)
    case step(code: Int32, message: String)
    case execute(code: Int32, message: String, sql: String)

    var description: String {
        switch self {
        case let .open(code, message):
            return "SQLite open failed (\(code)): \(message)"
        case let .prepare(code, message, sql):
            return "SQLite prepare failed (\(code)): \(message) [\(sql)]"
        case let .bind(code, message, index):
            return "SQLite bind failed at index \(index) (\(code)): \(message)"
        case let .step(code, message):
            return "SQLite step failed (\(code)): \(message)"
        case let .execute(code, message, sql):
            return "SQLite exec failed (\(code)): \(message) [\(sql)]"
        }
    }
}

/// A value that can be bound to a statement parameter.
enum SQLiteValue: Sendable {
    case integer(Int64)
    case real(Double)
    case text(String)
    case null
}

/// Types that can be bound to statement parameters.
protocol SQLiteBindable: Sendable {
    var sqliteValue: SQLiteValue { get }
}

extension Int64: SQLiteBindable {
    var sqliteValue: SQLiteValue { .integer(self) }
}

extension Int: SQLiteBindable {
    var sqliteValue: SQLiteValue { .integer(Int64(self)) }
}

extension Double: SQLiteBindable {
    var sqliteValue: SQLiteValue { .real(self) }
}

extension String: SQLiteBindable {
    var sqliteValue: SQLiteValue { .text(self) }
}

extension Bool: SQLiteBindable {
    var sqliteValue: SQLiteValue { .integer(self ? 1 : 0) }
}

extension Optional: SQLiteBindable where Wrapped: SQLiteBindable {
    var sqliteValue: SQLiteValue { self?.sqliteValue ?? .null }
}

/// Thin wrapper over a SQLite connection.
///
/// Not thread-safe by itself: the connection is opened with `SQLITE_OPEN_NOMUTEX` and callers
/// (`ClipStore`) must serialize every access.
final class SQLiteDatabase {
    fileprivate let handle: OpaquePointer

    /// Opens (creating if needed) the database file at `url`, creating its parent directory.
    convenience init(url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try self.init(path: url.path)
    }

    /// Opens a private in-memory database.
    static func inMemory() throws -> SQLiteDatabase {
        try SQLiteDatabase(path: ":memory:")
    }

    private init(path: String) throws {
        var connection: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX
        let code = sqlite3_open_v2(path, &connection, flags, nil)
        guard code == SQLITE_OK, let connection else {
            let message = connection.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close_v2(connection)
            throw SQLiteError.open(code: code, message: message)
        }
        handle = connection
        // From here on, `deinit` closes the connection if configuration throws.
        sqlite3_busy_timeout(handle, 5_000)
        // `secure_delete` zeroes deleted content in the file instead of just unlinking it, so
        // deleted clipboard entries do not linger in free pages.
        try execute("""
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA foreign_keys = ON;
            PRAGMA secure_delete = ON;
            """)
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    fileprivate var errorMessage: String {
        String(cString: sqlite3_errmsg(handle))
    }

    /// Executes one or more SQL statements without parameters or results.
    func execute(_ sql: String) throws {
        var errorPointer: UnsafeMutablePointer<CChar>?
        let code = sqlite3_exec(handle, sql, nil, nil, &errorPointer)
        guard code == SQLITE_OK else {
            let message = errorPointer.map { String(cString: $0) } ?? errorMessage
            sqlite3_free(errorPointer)
            throw SQLiteError.execute(code: code, message: message, sql: sql)
        }
    }

    /// Compiles a single SQL statement. The statement is finalized when released.
    func prepare(_ sql: String) throws -> SQLiteStatement {
        var statement: OpaquePointer?
        let code = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard code == SQLITE_OK, let statement else {
            sqlite3_finalize(statement)
            throw SQLiteError.prepare(code: code, message: errorMessage, sql: sql)
        }
        return SQLiteStatement(handle: statement, database: self)
    }

    /// Prepares, binds and runs a statement to completion, discarding any rows.
    func run(_ sql: String, _ arguments: [any SQLiteBindable] = []) throws {
        let statement = try prepare(sql)
        try statement.bind(arguments)
        while try statement.step() {}
    }

    /// Prepares and binds a statement, mapping every resulting row.
    func query<T>(
        _ sql: String,
        _ arguments: [any SQLiteBindable] = [],
        map: (SQLiteStatement) throws -> T
    ) throws -> [T] {
        let statement = try prepare(sql)
        try statement.bind(arguments)
        var rows: [T] = []
        while try statement.step() {
            rows.append(try map(statement))
        }
        return rows
    }

    /// Runs `body` inside a transaction, committing on success and rolling back on error.
    /// Nested calls use savepoints.
    @discardableResult
    func transaction<T>(_ body: () throws -> T) throws -> T {
        let isNested = sqlite3_get_autocommit(handle) == 0
        let savepoint = "nested_transaction"
        try execute(isNested ? "SAVEPOINT \(savepoint)" : "BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute(isNested ? "RELEASE \(savepoint)" : "COMMIT")
            return result
        } catch {
            if isNested {
                try? execute("ROLLBACK TO \(savepoint); RELEASE \(savepoint)")
            } else {
                try? execute("ROLLBACK")
            }
            throw error
        }
    }

    var lastInsertRowID: Int64 {
        sqlite3_last_insert_rowid(handle)
    }

    /// Rows changed since the connection was opened.
    var totalChanges: Int {
        Int(sqlite3_total_changes(handle))
    }

    /// Number of rows changed by the most recent INSERT, UPDATE or DELETE.
    var changes: Int {
        Int(sqlite3_changes(handle))
    }

    func userVersion() throws -> Int {
        let statement = try prepare("PRAGMA user_version")
        guard try statement.step() else { return 0 }
        return statement.int(at: 0)
    }

    func setUserVersion(_ version: Int) throws {
        try execute("PRAGMA user_version = \(version)")
    }
}

/// A prepared statement. Finalized automatically on deinit.
final class SQLiteStatement {
    private let handle: OpaquePointer
    // Keeps the connection alive for as long as the statement exists.
    private let database: SQLiteDatabase

    // Tells SQLite to copy bound strings, since Swift's temporary C strings do not outlive the call.
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    fileprivate init(handle: OpaquePointer, database: SQLiteDatabase) {
        self.handle = handle
        self.database = database
    }

    deinit {
        sqlite3_finalize(handle)
    }

    /// Binds `arguments` to parameters 1...n.
    func bind(_ arguments: [any SQLiteBindable]) throws {
        for (offset, argument) in arguments.enumerated() {
            try bind(argument.sqliteValue, at: Int32(offset + 1))
        }
    }

    /// Binds `value` to the 1-based parameter `index`.
    func bind(_ value: SQLiteValue, at index: Int32) throws {
        let code: Int32
        switch value {
        case let .integer(number):
            code = sqlite3_bind_int64(handle, index, number)
        case let .real(number):
            code = sqlite3_bind_double(handle, index, number)
        case let .text(string):
            // Explicit byte length so strings with embedded NUL characters are stored whole.
            code = sqlite3_bind_text(handle, index, string, Int32(string.utf8.count), Self.transient)
        case .null:
            code = sqlite3_bind_null(handle, index)
        }
        guard code == SQLITE_OK else {
            throw SQLiteError.bind(code: code, message: database.errorMessage, index: index)
        }
    }

    /// Advances to the next row. Returns `true` if a row is available, `false` when done.
    @discardableResult
    func step() throws -> Bool {
        let code = sqlite3_step(handle)
        switch code {
        case SQLITE_ROW:
            return true
        case SQLITE_DONE:
            return false
        default:
            throw SQLiteError.step(code: code, message: database.errorMessage)
        }
    }

    func reset() {
        sqlite3_reset(handle)
        sqlite3_clear_bindings(handle)
    }

    // MARK: Column access (0-based indexes)

    func isNull(at column: Int32) -> Bool {
        sqlite3_column_type(handle, column) == SQLITE_NULL
    }

    func int64(at column: Int32) -> Int64 {
        sqlite3_column_int64(handle, column)
    }

    func int(at column: Int32) -> Int {
        Int(sqlite3_column_int64(handle, column))
    }

    func double(at column: Int32) -> Double {
        sqlite3_column_double(handle, column)
    }

    func bool(at column: Int32) -> Bool {
        sqlite3_column_int64(handle, column) != 0
    }

    func string(at column: Int32) -> String? {
        guard let text = sqlite3_column_text(handle, column) else { return nil }
        let length = Int(sqlite3_column_bytes(handle, column))
        return String(decoding: UnsafeBufferPointer(start: text, count: length), as: UTF8.self)
    }

    func optionalInt64(at column: Int32) -> Int64? {
        isNull(at: column) ? nil : int64(at: column)
    }

    func optionalInt(at column: Int32) -> Int? {
        isNull(at: column) ? nil : int(at: column)
    }
}
