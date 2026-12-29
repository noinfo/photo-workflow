import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

public struct DatabaseError: Error, CustomStringConvertible {
    public let description: String
}

/// A thin layer over the system's SQLite. One connection, used by one thread at a time.
public final class Database: @unchecked Sendable {
    private var handle: OpaquePointer?
    private let lock = NSRecursiveLock()

    public init(_ url: URL) throws {
        guard sqlite3_open(url.path, &handle) == SQLITE_OK else { throw error() }
        try run("PRAGMA journal_mode = WAL")
        try run("PRAGMA foreign_keys = ON")
        // A power cut must not lose a photo that was reported as imported.
        try run("PRAGMA synchronous = FULL")
    }

    deinit { sqlite3_close(handle) }

    private func error() -> DatabaseError {
        DatabaseError(description: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "The database could not be opened")
    }

    public func run(_ sql: String, _ values: [Any?] = []) throws {
        _ = try rows(sql, values) { _ in }
    }

    public func rows<T>(_ sql: String, _ values: [Any?] = [], _ read: (Row) throws -> T) throws -> [T] {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else { throw error() }
        defer { sqlite3_finalize(statement) }
        // Tells SQLite to copy the text, because the Swift string is gone after the call.
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case nil: sqlite3_bind_null(statement, position)
            case let value as String: sqlite3_bind_text(statement, position, value, -1, copy)
            case let value as Int: sqlite3_bind_int64(statement, position, Int64(value))
            case let value as Int64: sqlite3_bind_int64(statement, position, value)
            case let value as Double: sqlite3_bind_double(statement, position, value)
            case let value as Date: sqlite3_bind_double(statement, position, value.timeIntervalSince1970)
            default: throw DatabaseError(description: "Unsupported value: \(String(describing: value))")
            }
        }
        var result: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: result.append(try read(Row(statement: statement)))
            case SQLITE_DONE: return result
            default: throw error()
            }
        }
    }

    /// Everything in `work` is saved together or not at all.
    public func transaction<T>(_ work: () throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        try run("BEGIN IMMEDIATE")
        do {
            let result = try work()
            try run("COMMIT")
            return result
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    public struct Row {
        let statement: OpaquePointer?

        public func text(_ column: Int) -> String? {
            sqlite3_column_text(statement, Int32(column)).map { String(cString: $0) }
        }
        public func int(_ column: Int) -> Int64 { sqlite3_column_int64(statement, Int32(column)) }
        public func double(_ column: Int) -> Double { sqlite3_column_double(statement, Int32(column)) }
        public func date(_ column: Int) -> Date? {
            guard sqlite3_column_type(statement, Int32(column)) != SQLITE_NULL else { return nil }
            return Date(timeIntervalSince1970: sqlite3_column_double(statement, Int32(column)))
        }
    }
}
