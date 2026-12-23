import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

/// მხოლოდ კითხვადი SQLite. ნაკადებისთვის უსაფრთხოა (ერთი საკეტი, მომზადებული მოთხოვნების კეში).
public final class SQLiteDB: @unchecked Sendable {
    private var db: OpaquePointer?
    private var cache: [String: OpaquePointer] = [:]
    private let lock = NSLock()

    public struct Row {
        fileprivate let s: OpaquePointer
        public func int(_ i: Int32) -> Int? { sqlite3_column_type(s, i) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s, i)) }
        public func double(_ i: Int32) -> Double? { sqlite3_column_type(s, i) == SQLITE_NULL ? nil : sqlite3_column_double(s, i) }
        public func text(_ i: Int32) -> String? { sqlite3_column_text(s, i).map { String(cString: $0) } }
        public func str(_ i: Int32) -> String { text(i) ?? "" }
    }
    public enum Value { case int(Int), text(String), null }
    public struct DBError: Error, LocalizedError { public let message: String; public var errorDescription: String? { "მონაცემთა ბაზის შეცდომა: \(message)" } }

    public init(path: String) throws {
        // immutable=1: ბანდლის ფაილი იკითხება -wal/-shm ფაილების გარეშე
        let uri = "file:" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path) + "?immutable=1"
        guard sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            let m = db.map { String(cString: sqlite3_errmsg($0)) } ?? "open"
            sqlite3_close(db); throw DBError(message: m)
        }
        sqlite3_exec(db, "pragma mmap_size=33554432; pragma cache_size=-2048; pragma temp_store=memory;", nil, nil, nil)
    }
    deinit { cache.values.forEach { sqlite3_finalize($0) }; sqlite3_close(db) }

    public func query<T>(_ sql: String, _ args: [Value] = [], _ map: (Row) -> T?) throws -> [T] {
        lock.lock(); defer { lock.unlock() }
        let st: OpaquePointer
        if let c = cache[sql] { st = c } else {
            var p: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &p, nil) == SQLITE_OK, let q = p else { throw DBError(message: String(cString: sqlite3_errmsg(db)) + " — " + sql) }
            cache[sql] = q; st = q
        }
        defer { sqlite3_reset(st); sqlite3_clear_bindings(st) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, a) in args.enumerated() {
            switch a {
            case .int(let n): sqlite3_bind_int64(st, Int32(i + 1), Int64(n))
            case .text(let t): sqlite3_bind_text(st, Int32(i + 1), t, -1, transient)
            case .null: sqlite3_bind_null(st, Int32(i + 1))
            }
        }
        var out: [T] = []
        while true {
            let rc = sqlite3_step(st)
            if rc == SQLITE_ROW { if let v = map(Row(s: st)) { out.append(v) } } else if rc == SQLITE_DONE { return out } else { throw DBError(message: String(cString: sqlite3_errmsg(db))) }
        }
    }
    public func integrity() throws -> Bool { try query("pragma quick_check") { $0.text(0) } == ["ok"] }
}
