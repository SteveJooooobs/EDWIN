import Foundation
import SQLite3

enum StorageError: LocalizedError {
    case database
    var errorDescription: String? { "本机数据库无法读写，请检查可用空间和文件权限。" }
}

final class Storage {
    private var db: OpaquePointer?

    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
        let path = directory.appendingPathComponent("inbox.sqlite").path
        guard sqlite3_open(path, &db) == SQLITE_OK,
              sqlite3_exec(db, "CREATE TABLE IF NOT EXISTS notebook (id INTEGER PRIMARY KEY, content BLOB NOT NULL)", nil, nil, nil) == SQLITE_OK
        else { throw StorageError.database }
    }

    deinit { sqlite3_close(db) }

    func load() throws -> Notebook {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT content FROM notebook WHERE id=1", -1, &stmt, nil) == SQLITE_OK else { throw StorageError.database }
        switch sqlite3_step(stmt) {
        case SQLITE_DONE: return Notebook()
        case SQLITE_ROW:
            guard let bytes = sqlite3_column_blob(stmt, 0) else { throw StorageError.database }
            return try JSONDecoder().decode(Notebook.self, from:Data(bytes:bytes, count:Int(sqlite3_column_bytes(stmt,0))))
        default: throw StorageError.database
        }
    }

    // 原文、拆分结果和交接记录按同一份快照提交，避免中途退出只写入部分事项。
    func save(_ book: Notebook) throws {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO notebook VALUES (1,?)", -1, &stmt, nil) == SQLITE_OK else { throw StorageError.database }
        let data = try JSONEncoder().encode(book)
        try data.withUnsafeBytes { bytes in
            guard sqlite3_bind_blob(stmt, 1, bytes.baseAddress, Int32(bytes.count), unsafeBitCast(-1, to:sqlite3_destructor_type.self)) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else { throw StorageError.database }
        }
    }
}
