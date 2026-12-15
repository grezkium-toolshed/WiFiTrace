import Foundation
import SQLite3

// Keep all disk work off the UI thread, and never write network or device identifiers.
actor History {
    static let retention: TimeInterval = 24 * 60 * 60
    private let directory: URL?
    private var database: Connection?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(directory: URL? = nil) {
        self.directory = directory
    }

    private final class Connection {
        let handle: OpaquePointer
        init(directory: URL?) throws {
            let manager = FileManager.default
            let directory = try directory ?? manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
                .appendingPathComponent("WiFiTrace", isDirectory: true)
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            let path = directory.appendingPathComponent("history.sqlite").path
            var pointer: OpaquePointer?
            guard sqlite3_open_v2(path, &pointer, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
                  let pointer else {
                if let pointer { sqlite3_close(pointer) }
                throw Failure.open
            }
            handle = pointer
            sqlite3_busy_timeout(handle, 700)
        }
        deinit { sqlite3_close(handle) }

        func exec(_ sql: String) throws {
            guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.command }
        }
        func statement<T>(_ sql: String, _ body: (OpaquePointer) throws -> T) throws -> T {
            var raw: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &raw, nil) == SQLITE_OK, let raw else { throw Failure.command }
            defer { sqlite3_finalize(raw) }
            return try body(raw)
        }
    }

    private enum Failure: Error { case open, command, decode }

    private func connection() throws -> Connection {
        if let database { return database }
        let db = try Connection(directory: directory)
        try db.exec("""
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=NORMAL;
            PRAGMA secure_delete=ON;
            CREATE TABLE IF NOT EXISTS samples (at REAL PRIMARY KEY, payload BLOB NOT NULL) WITHOUT ROWID;
            """)
        database = db
        return db
    }

    private func prune(_ db: Connection, now: Date) throws {
        // A backwards clock correction is not a request to delete newer readings.
        try db.statement("DELETE FROM samples WHERE at < ?") { query in
            sqlite3_bind_double(query, 1, now.timeIntervalSince1970 - Self.retention)
            guard sqlite3_step(query) == SQLITE_DONE else { throw Failure.command }
        }
    }

    func recent() throws -> [Sample] {
        let db = try connection()
        try prune(db, now: Date())
        return try db.statement("SELECT payload FROM samples WHERE at <= ? ORDER BY at DESC LIMIT 45000") { query in
            sqlite3_bind_double(query, 1, Date.now.timeIntervalSince1970)
            var buffer = [Sample]()
            while true {
                switch sqlite3_step(query) {
                case SQLITE_DONE: return buffer.reversed()
                case SQLITE_ROW:
                    guard let blob = sqlite3_column_blob(query, 0) else { throw Failure.decode }
                    let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(query, 0)))
                    buffer.append(try decoder.decode(Sample.self, from: data))
                default: throw Failure.command
                }
            }
        }
    }

    func append(_ sample: Sample) throws {
        let db = try connection()
        let data = try encoder.encode(sample)
        try db.statement("INSERT OR REPLACE INTO samples (at, payload) VALUES (?, ?)") { query in
            sqlite3_bind_double(query, 1, sample.time.timeIntervalSince1970)
            try data.withUnsafeBytes { bytes in
                defer { sqlite3_clear_bindings(query) }
                guard sqlite3_bind_blob(query, 2, bytes.baseAddress, Int32(bytes.count), nil) == SQLITE_OK,
                      sqlite3_step(query) == SQLITE_DONE else { throw Failure.command }
            }
        }
        try prune(db, now: Date())
    }

    func clear() throws {
        let db = try connection()
        try db.exec("DELETE FROM samples")
        try db.exec("PRAGMA wal_checkpoint(TRUNCATE)")
    }

    static func csv(_ rows: [Sample]) -> String {
        let time = ISO8601DateFormatter()
        time.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var file = Recording.header + "\r\n"
        for point in rows {
            let r = point.radio
            let modes = point.displays?.external.map {
                "\($0.width)x\($0.height)" + ($0.hertz.map { "@\($0)Hz" } ?? "")
            }.joined(separator: " + ") ?? ""
            let fields: [String] = [
                time.string(from: point.time), r.state.rawValue, r.band ?? "",
                r.channel.map(String.init) ?? "", r.width.map(String.init) ?? "",
                r.noise.map(String.init) ?? "", r.signal.map(String.init) ?? "",
                r.txMbps.map { String($0) } ?? "", point.probe.rawValue,
                point.latency.map { String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "",
                point.displays.map { $0.builtIn ? "1" : "0" } ?? "",
                point.displays.map { String($0.external.count) } ?? "", modes, point.marked ? "1" : "0"
            ]
            file += fields.joined(separator: ",") + "\r\n"
        }
        return file
    }
}
