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
        do {
            for url in legacyStores where FileManager.default.fileExists(atPath: url.path) {
                try importLegacy(from: url, into: container.mainContext, passwords: PasswordStore.shared)
            }
            AppEnvironment.defaults.set(true, forKey: key)
        } catch {
            // 旧文件原样保留，下次启动再试
            NSLog("SSHDock: 导入旧数据失败：%@", error.localizedDescription)
        }
    }

    /// 只读打开旧库，把连接抄进新库。旧库可能属于别的程序，所以绝不写它，也不让 SwiftData 打开它。
    @discardableResult
    static func importLegacy(from url: URL, into context: ModelContext, passwords: any PasswordStoring) throws -> Int {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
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
