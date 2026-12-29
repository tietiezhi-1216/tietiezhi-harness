import Foundation
import SQLite3

public enum SQLiteError: Error, LocalizedError, Sendable {
    case openFailed(message: String)
    case prepareFailed(message: String)
    case stepFailed(message: String)
    case executeFailed(message: String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let message): return "SQLite open failed: \(message)"
        case .prepareFailed(let message): return "SQLite prepare failed: \(message)"
        case .stepFailed(let message): return "SQLite step failed: \(message)"
        case .executeFailed(let message): return "SQLite execute failed: \(message)"
        }
    }
}

public actor SQLiteDatabase {
    private static let transientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private nonisolated(unsafe) let handle: OpaquePointer
    public let path: String

    public init(url: URL?) throws {
        if let url {
            let directory = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            self.path = url.path
        } else {
            self.path = ":memory:"
        }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let openResult = sqlite3_open_v2(self.path, &db, flags, nil)
        guard openResult == SQLITE_OK, let openedDB = db else {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            if let db { sqlite3_close_v2(db) }
            throw SQLiteError.openFailed(message: message)
        }

        do {
            try Self.configurePragmas(on: openedDB, isInMemory: url == nil)
            try Self.migrateIfNeeded(on: openedDB)
        } catch {
            sqlite3_close_v2(openedDB)
            throw error
        }
        self.handle = openedDB
    }

    public init(inMemory: Bool = true) throws {
        if inMemory {
            try self.init(url: nil)
        } else {
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("tietiezhi-harness-\(UUID().uuidString).sqlite")
            try self.init(url: tempURL)
        }
    }

    deinit {
        sqlite3_close_v2(handle)
    }

    public func inTransaction<T: Sendable>(
        _ body: @Sendable (OpaquePointer) throws -> T
    ) throws -> T {
        try Self.executeRaw("BEGIN IMMEDIATE;", on: handle)
        do {
            let result = try body(handle)
            try Self.executeRaw("COMMIT;", on: handle)
            return result
        } catch {
            try? Self.executeRaw("ROLLBACK;", on: handle)
            throw error
        }
    }

    public func read<T: Sendable>(
        _ body: @Sendable (OpaquePointer) throws -> T
    ) throws -> T {
        try body(handle)
    }

    public func currentJournalMode() throws -> String {
        try read { db in
            let stmt = try Self.prepare("PRAGMA journal_mode;", on: db)
            defer { sqlite3_finalize(stmt) }
            let rc = sqlite3_step(stmt)
            guard rc == SQLITE_ROW else {
                throw SQLiteError.stepFailed(message: "\(Self.lastErrorMessage(db)) (rc=\(rc))")
            }
            return Self.columnText(stmt, index: 0) ?? ""
        }
    }

    // MARK: - Synchronous Statement Helpers

    public enum BindValue: Sendable {
        case text(String)
        case int(Int)
        case double(Double)
        case bool(Bool)
        case date(Date)
        case null

        public static func optionalText(_ value: String?) -> BindValue { value.map(Self.text) ?? .null }
        public static func optionalInt(_ value: Int?) -> BindValue { value.map(Self.int) ?? .null }
        public static func optionalDouble(_ value: Double?) -> BindValue { value.map(Self.double) ?? .null }
        public static func optionalDate(_ value: Date?) -> BindValue { value.map(Self.date) ?? .null }
    }

    public nonisolated static func executeRaw(_ sql: String, on db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let message = errMsg.map { String(cString: $0) } ?? lastErrorMessage(db)
            sqlite3_free(errMsg)
            throw SQLiteError.executeFailed(message: message)
        }
    }

    public nonisolated static func prepare(_ sql: String, on db: OpaquePointer) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let prepared = stmt else {
            throw SQLiteError.prepareFailed(message: lastErrorMessage(db))
        }
        return prepared
    }

    public nonisolated static func bind(_ values: [BindValue], to stmt: OpaquePointer) {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            switch value {
            case .text(let v): bindText(stmt, index: index, value: v)
            case .int(let v): bindInt(stmt, index: index, value: v)
            case .double(let v): bindDouble(stmt, index: index, value: v)
            case .bool(let v): bindBool(stmt, index: index, value: v)
            case .date(let v): bindDate(stmt, index: index, value: v)
            case .null: sqlite3_bind_null(stmt, index)
            }
        }
    }

    public nonisolated static func execute(_ sql: String, params: [BindValue] = [], on db: OpaquePointer) throws {
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bind(params, to: stmt)
        try stepDone(stmt, on: db)
    }

    public nonisolated static func queryRows<T>(
        _ sql: String,
        params: [BindValue] = [],
        on db: OpaquePointer,
        decode: (OpaquePointer) throws -> T?
    ) throws -> [T] {
        let stmt = try prepare(sql, on: db)
        defer { sqlite3_finalize(stmt) }
        bind(params, to: stmt)
        var results: [T] = []
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW {
            if let item = try decode(stmt) {
                results.append(item)
            }
            rc = sqlite3_step(stmt)
        }
        guard rc == SQLITE_DONE else {
            throw SQLiteError.stepFailed(message: "\(lastErrorMessage(db)) (rc=\(rc))")
        }
        return results
    }

    public nonisolated static func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    public nonisolated static func decodeJSON<T: Decodable>(_ type: T.Type, from text: String?) -> T? {
        guard let text, let data = text.data(using: .utf8) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(T.self, from: data)
    }

    public nonisolated static func decodeJSONThrowing<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(T.self, from: Data(text.utf8))
    }

    public nonisolated static func stepDone(_ stmt: OpaquePointer, on db: OpaquePointer) throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw SQLiteError.stepFailed(message: "\(lastErrorMessage(db)) (rc=\(rc))")
        }
    }

    public nonisolated static func bindText(_ stmt: OpaquePointer, index: Int32, value: String) {
        _ = value.withCString { cStr in
            sqlite3_bind_text(stmt, index, cStr, -1, transientDestructor)
        }
    }

    public nonisolated static func bindOptionalText(_ stmt: OpaquePointer, index: Int32, value: String?) {
        if let value {
            bindText(stmt, index: index, value: value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    public nonisolated static func bindInt(_ stmt: OpaquePointer, index: Int32, value: Int) {
        sqlite3_bind_int64(stmt, index, sqlite3_int64(value))
    }

    public nonisolated static func bindBool(_ stmt: OpaquePointer, index: Int32, value: Bool) {
        sqlite3_bind_int64(stmt, index, value ? 1 : 0)
    }

    public nonisolated static func bindDouble(_ stmt: OpaquePointer, index: Int32, value: Double) {
        sqlite3_bind_double(stmt, index, value)
    }

    public nonisolated static func bindOptionalDouble(_ stmt: OpaquePointer, index: Int32, value: Double?) {
        if let value {
            sqlite3_bind_double(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    public nonisolated static func bindDate(_ stmt: OpaquePointer, index: Int32, value: Date) {
        sqlite3_bind_double(stmt, index, value.timeIntervalSince1970)
    }

    public nonisolated static func bindOptionalDate(_ stmt: OpaquePointer, index: Int32, value: Date?) {
        if let value {
            sqlite3_bind_double(stmt, index, value.timeIntervalSince1970)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    public nonisolated static func columnText(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let cPtr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: cPtr)
    }

    public nonisolated static func columnInt(_ stmt: OpaquePointer, index: Int32) -> Int {
        Int(sqlite3_column_int64(stmt, index))
    }

    public nonisolated static func columnOptionalInt(_ stmt: OpaquePointer, index: Int32) -> Int? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }

    public nonisolated static func columnBool(_ stmt: OpaquePointer, index: Int32) -> Bool {
        sqlite3_column_int64(stmt, index) != 0
    }

    public nonisolated static func columnDouble(_ stmt: OpaquePointer, index: Int32) -> Double {
        sqlite3_column_double(stmt, index)
    }

    public nonisolated static func columnOptionalDouble(_ stmt: OpaquePointer, index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }

    public nonisolated static func columnDate(_ stmt: OpaquePointer, index: Int32) -> Date {
        Date(timeIntervalSince1970: sqlite3_column_double(stmt, index))
    }

    public nonisolated static func columnOptionalDate(_ stmt: OpaquePointer, index: Int32) -> Date? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Date(timeIntervalSince1970: sqlite3_column_double(stmt, index))
    }

    public nonisolated static func lastErrorMessage(_ db: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(db))
    }

    public struct Row {
        public let stmt: OpaquePointer
        public init(_ stmt: OpaquePointer) { self.stmt = stmt }
        public func text(_ i: Int32) -> String? { SQLiteDatabase.columnText(stmt, index: i) }
        public func uuid(_ i: Int32) -> UUID? { text(i).flatMap(UUID.init(uuidString:)) }
        public func int(_ i: Int32) -> Int { SQLiteDatabase.columnInt(stmt, index: i) }
        public func optInt(_ i: Int32) -> Int? { SQLiteDatabase.columnOptionalInt(stmt, index: i) }
        public func bool(_ i: Int32) -> Bool { SQLiteDatabase.columnBool(stmt, index: i) }
        public func double(_ i: Int32) -> Double { SQLiteDatabase.columnDouble(stmt, index: i) }
        public func optDouble(_ i: Int32) -> Double? { SQLiteDatabase.columnOptionalDouble(stmt, index: i) }
        public func date(_ i: Int32) -> Date { SQLiteDatabase.columnDate(stmt, index: i) }
        public func optDate(_ i: Int32) -> Date? { SQLiteDatabase.columnOptionalDate(stmt, index: i) }
    }

    // MARK: - Pragmas & Migrations

    private nonisolated static func configurePragmas(on db: OpaquePointer, isInMemory: Bool) throws {
        try executeRaw("PRAGMA busy_timeout = 5000;", on: db)
        try executeRaw("PRAGMA foreign_keys = ON;", on: db)
        if !isInMemory {
            try executeRaw("PRAGMA journal_mode = WAL;", on: db)
            try executeRaw("PRAGMA synchronous = NORMAL;", on: db)
        } else {
            try executeRaw("PRAGMA journal_mode = MEMORY;", on: db)
            try executeRaw("PRAGMA synchronous = NORMAL;", on: db)
        }
    }

    private nonisolated static func migrateIfNeeded(on db: OpaquePointer) throws {
        let versionStmt = try prepare("PRAGMA user_version;", on: db)
        let currentVersion: Int
        do {
            defer { sqlite3_finalize(versionStmt) }
            let rc = sqlite3_step(versionStmt)
            guard rc == SQLITE_ROW else {
                throw SQLiteError.stepFailed(message: "\(lastErrorMessage(db)) (rc=\(rc))")
            }
            currentVersion = Int(sqlite3_column_int64(versionStmt, 0))
        }

        if currentVersion < 1 {
            try executeRaw("BEGIN IMMEDIATE;", on: db)
            do {
                try executeRaw(schemaV1SQL, on: db)
                try executeRaw("PRAGMA user_version = 1;", on: db)
                try executeRaw("COMMIT;", on: db)
            } catch {
                try? executeRaw("ROLLBACK;", on: db)
                throw error
            }
        }

        if currentVersion < 2 {
            try executeRaw("BEGIN IMMEDIATE;", on: db)
            do {
                let existingColumns = Set(try queryRows("PRAGMA table_info(messages);", on: db) { stmt in
                    columnText(stmt, index: 1)
                })
                if !existingColumns.contains("response_model_id") {
                    try executeRaw("ALTER TABLE messages ADD COLUMN response_model_id TEXT;", on: db)
                }
                if !existingColumns.contains("duration_ms") {
                    try executeRaw("ALTER TABLE messages ADD COLUMN duration_ms INTEGER;", on: db)
                }
                try executeRaw("PRAGMA user_version = 2;", on: db)
                try executeRaw("COMMIT;", on: db)
            } catch {
                try? executeRaw("ROLLBACK;", on: db)
                throw error
            }
        }

        if currentVersion < 3 {
            try executeRaw("BEGIN IMMEDIATE;", on: db)
            do {
                let existingAgentColumns = Set(try queryRows("PRAGMA table_info(agents);", on: db) { stmt in
                    columnText(stmt, index: 1)
                })
                if !existingAgentColumns.contains("avatar_id") {
                    try executeRaw("ALTER TABLE agents ADD COLUMN avatar_id TEXT;", on: db)
                }
                try executeRaw("PRAGMA user_version = 3;", on: db)
                try executeRaw("COMMIT;", on: db)
            } catch {
                try? executeRaw("ROLLBACK;", on: db)
                throw error
            }
        }

        if currentVersion < 4 {
            try executeRaw("BEGIN IMMEDIATE;", on: db)
            do {
                let existingMessageColumns = Set(try queryRows("PRAGMA table_info(messages);", on: db) { stmt in
                    columnText(stmt, index: 1)
                })
                if !existingMessageColumns.contains("first_token_ms") {
                    try executeRaw("ALTER TABLE messages ADD COLUMN first_token_ms INTEGER;", on: db)
                }
                try executeRaw("PRAGMA user_version = 4;", on: db)
                try executeRaw("COMMIT;", on: db)
            } catch {
                try? executeRaw("ROLLBACK;", on: db)
                throw error
            }
        }
    }

    private static let schemaV1SQL = """
    CREATE TABLE IF NOT EXISTS conversations (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        is_title_auto_generated INTEGER NOT NULL DEFAULT 0,
        workspace_path TEXT NOT NULL,
        agent_id TEXT NOT NULL,
        vendor TEXT NOT NULL,
        model_id TEXT NOT NULL,
        thinking_level TEXT NOT NULL,
        compacted_summary TEXT,
        compacted_message_count INTEGER NOT NULL DEFAULT 0,
        total_input_tokens INTEGER NOT NULL DEFAULT 0,
        total_output_tokens INTEGER NOT NULL DEFAULT 0,
        total_reasoning_tokens INTEGER NOT NULL DEFAULT 0,
        total_cached_input_tokens INTEGER NOT NULL DEFAULT 0,
        total_estimated_cost_usd REAL,
        created_at REAL NOT NULL,
        updated_at REAL NOT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_conversations_updated_at
        ON conversations(updated_at DESC);

    CREATE TABLE IF NOT EXISTS messages (
        id TEXT PRIMARY KEY,
        conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
        sequence INTEGER NOT NULL,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        reasoning_content TEXT,
        tool_calls_json TEXT NOT NULL,
        tool_call_id TEXT,
        tool_name TEXT,
        usage_json TEXT,
        is_compacted INTEGER NOT NULL DEFAULT 0,
        created_at REAL NOT NULL,
        response_model_id TEXT,
        duration_ms INTEGER,
        first_token_ms INTEGER,
        UNIQUE(conversation_id, sequence)
    );

    CREATE INDEX IF NOT EXISTS idx_messages_conversation_seq
        ON messages(conversation_id, sequence);

    CREATE TABLE IF NOT EXISTS agents (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        summary TEXT NOT NULL,
        system_prompt TEXT NOT NULL,
        default_vendor TEXT NOT NULL,
        default_model_id TEXT NOT NULL,
        default_thinking_level TEXT NOT NULL,
        enabled_tool_ids_json TEXT NOT NULL,
        max_tool_iterations INTEGER NOT NULL,
        compaction_threshold_ratio REAL NOT NULL,
        is_built_in INTEGER NOT NULL DEFAULT 0,
        created_at REAL NOT NULL,
        updated_at REAL NOT NULL,
        avatar_id TEXT
    );

    CREATE TABLE IF NOT EXISTS provider_configs (
        vendor TEXT PRIMARY KEY,
        base_url TEXT NOT NULL,
        auth_preference TEXT NOT NULL,
        custom_model_ids_json TEXT NOT NULL,
        is_enabled INTEGER NOT NULL DEFAULT 1
    );

    CREATE TABLE IF NOT EXISTS tool_settings (
        tool_id TEXT PRIMARY KEY,
        display_name TEXT NOT NULL,
        description TEXT NOT NULL,
        category TEXT NOT NULL,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        parameters_json TEXT NOT NULL
    );

    CREATE TABLE IF NOT EXISTS automation_jobs (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        prompt TEXT NOT NULL,
        agent_id TEXT NOT NULL,
        vendor TEXT NOT NULL,
        model_id TEXT NOT NULL,
        thinking_level TEXT NOT NULL,
        workspace_path TEXT NOT NULL,
        schedule_json TEXT NOT NULL,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        last_run_at REAL,
        next_run_at REAL,
        last_status TEXT,
        last_conversation_id TEXT,
        last_error TEXT,
        created_at REAL NOT NULL,
        updated_at REAL NOT NULL
    );

    CREATE TABLE IF NOT EXISTS automation_runs (
        id TEXT PRIMARY KEY,
        job_id TEXT NOT NULL REFERENCES automation_jobs(id) ON DELETE CASCADE,
        conversation_id TEXT,
        started_at REAL NOT NULL,
        finished_at REAL,
        status TEXT NOT NULL,
        summary TEXT NOT NULL,
        tokens_used INTEGER NOT NULL DEFAULT 0
    );

    CREATE INDEX IF NOT EXISTS idx_automation_runs_job_started
        ON automation_runs(job_id, started_at DESC);

    CREATE TABLE IF NOT EXISTS usage_ledger (
        id TEXT PRIMARY KEY,
        conversation_id TEXT,
        vendor TEXT NOT NULL,
        model_id TEXT NOT NULL,
        input_tokens INTEGER NOT NULL,
        output_tokens INTEGER NOT NULL,
        reasoning_tokens INTEGER NOT NULL,
        cached_input_tokens INTEGER NOT NULL,
        estimated_cost_usd REAL,
        created_at REAL NOT NULL
    );

    CREATE INDEX IF NOT EXISTS idx_usage_ledger_created_at
        ON usage_ledger(created_at DESC);
    """
}
