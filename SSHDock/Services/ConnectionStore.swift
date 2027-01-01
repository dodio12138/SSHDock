// ConnectionStore.swift
// SSHDock
//
// 数据库用 SSHDock 自己的文件夹。不能用 SwiftData 的默认位置：没有沙盒时那是
// 所有程序共用的 ~/Library/Application Support/default.store，会互相清掉对方的表。
// 打不开时只报告，绝不删除文件。

import Foundation
import SwiftData
import SQLite3

enum ConnectionStore {

    static var storeURL: URL { AppEnvironment.dataDirectory.appending(path: "Connections.store") }

    static func open() throws -> ModelContainer {
        if AppEnvironment.usesMemoryOnly {
            return try ModelContainer(for: ConnectionItem.self,
                                      configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        let container = try open(at: storeURL)
        if !AppEnvironment.isIsolated { importLegacyOnce(into: container) }
        return container
    }

    static func open(at url: URL) throws -> ModelContainer {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        return try ModelContainer(for: ConnectionItem.self, configurations: ModelConfiguration(url: url))
    }

    // MARK: - 导入 1.0 的数据

    private static var legacyStores: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            home.appending(path: "Library/Application Support/default.store"),
            home.appending(path: "Library/Containers/\(AppEnvironment.bundleID)/Data/Library/Application Support/default.store")
        ]
    }

    private static func importLegacyOnce(into container: ModelContainer) {
        let key = "didImportLegacyStores"
        guard !AppEnvironment.defaults.bool(forKey: key) else { return }
        // 有读不了的就下次启动再试；已经导入的按 id 认得，不会重复
        if importLegacy(fromAll: legacyStores, into: container.mainContext, passwords: PasswordStore.shared) {
            AppEnvironment.defaults.set(true, forKey: key)
        }
    }

    /// 逐个导入，一个读不了不影响其他的。全部成功才返回 true。
    static func importLegacy(fromAll urls: [URL], into context: ModelContext, passwords: any PasswordStoring) -> Bool {
        var complete = true
        for url in urls where FileManager.default.fileExists(atPath: url.path) {
            do { try importLegacy(from: url, into: context, passwords: passwords) } catch {
                complete = false
                NSLog("SSHDock: 导入旧数据失败（%@）：%@", url.path, error.localizedDescription)
            }
        }
        return complete
    }

    /// 把旧库里的连接抄进新库。旧库可能属于别的程序，所以绝不写它，也不让 SwiftData 打开它。
    /// 读的是副本：SQLite 打开 WAL 库时要在旁边建文件，直接只读打开会失败。
    @discardableResult
    static func importLegacy(from url: URL, into context: ModelContext, passwords: any PasswordStoring) throws -> Int {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "SSHDock-import-\(UUID().uuidString)", directoryHint: .isDirectory)
        // 旧库里有明文密码，只让自己能读，用完就删
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: folder) }
        let copy = folder.appending(path: "legacy.store")
        try files.copyItem(at: url, to: copy)
        if files.fileExists(atPath: url.path + "-wal") {     // 还没并入主文件的最新改动
            try files.copyItem(atPath: url.path + "-wal", toPath: copy.path + "-wal")
        }

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(copy.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            throw LegacyImportError(message: String(cString: sqlite3_errmsg(db)))
        }

        func rows(_ sql: String, _ body: (OpaquePointer) throws -> Void) throws {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
                throw LegacyImportError(message: String(cString: sqlite3_errmsg(db)))
            }
            var code = sqlite3_step(statement)
            while code == SQLITE_ROW {
                try body(statement)
                code = sqlite3_step(statement)
            }
            guard code == SQLITE_DONE else {
                throw LegacyImportError(message: String(cString: sqlite3_errmsg(db)))
            }
        }

        // 表或列不存在都正常：可能是别的程序的库，或更早的版本
        var columns: [String: Int32] = [:]
        try rows("PRAGMA table_info(ZCONNECTIONITEM)") { s in
            columns[String(cString: sqlite3_column_text(s, 1))] = sqlite3_column_int(s, 0)
        }
        guard columns["ZID"] != nil, columns["ZHOST"] != nil else { return 0 }

        var known = Set(try context.fetch(FetchDescriptor<ConnectionItem>()).map(\.id) as [UUID])
        var imported = 0
        var nextSlot = 1      // 1.0 的收藏依次变成 ⌘1–⌘9
        do {
            try rows("SELECT * FROM ZCONNECTIONITEM") { s in
                func text(_ name: String) -> String? {
                    guard let i = columns[name], let value = sqlite3_column_text(s, i) else { return nil }
                    let string = String(cString: value)
                    return string.isEmpty ? nil : string
                }
                func int(_ name: String) -> Int? {
                    guard let i = columns[name], sqlite3_column_type(s, i) != SQLITE_NULL else { return nil }
                    return Int(sqlite3_column_int64(s, i))
                }
                func date(_ name: String) -> Date? {
                    guard let i = columns[name], sqlite3_column_type(s, i) != SQLITE_NULL else { return nil }
                    return Date(timeIntervalSinceReferenceDate: sqlite3_column_double(s, i))
                }

                let idColumn = columns["ZID"]!
                guard sqlite3_column_bytes(s, idColumn) == 16, let blob = sqlite3_column_blob(s, idColumn) else { return }
                let id = UUID(uuid: blob.loadUnaligned(as: uuid_t.self))
                guard known.insert(id).inserted else { return }

                if let password = text("ZPASSWORD") { try passwords.save(password, for: id) }
                let host = text("ZHOST") ?? ""
                let pinned = int("ZISFAVORITE") == 1 && nextSlot <= 9
                let item = ConnectionItem(
                    id: id, name: text("ZNAME") ?? host, host: host, user: text("ZUSER"),
                    port: int("ZPORT") ?? 22, sshKeyPath: text("ZSSHKEYPATH"), sshOptions: text("ZSSHOPTIONS"),
                    slot: pinned ? nextSlot : 0, lastUsedAt: date("ZLASTUSEDAT"),
                    createdAt: date("ZCREATEDAT") ?? Date(), updatedAt: date("ZUPDATEDAT") ?? Date())
                item.tagsRaw = text("ZTAGSRAW") ?? ""
                context.insert(item)
                if pinned { nextSlot += 1 }
                imported += 1
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return imported
    }
}

struct LegacyImportError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
