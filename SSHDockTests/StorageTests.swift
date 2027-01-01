// StorageTests.swift
// SSHDockTests

import Testing
import Foundation
import SwiftData
import SQLite3
@testable import SSHDock

@MainActor
struct StorageTests {

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "SSHDockTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func memoryContext() throws -> ModelContainer {
        try ModelContainer(for: ConnectionItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeDatabase(_ url: URL, _ sql: String) {
        var db: OpaquePointer?
        sqlite3_open(url.path, &db)
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
    }

    @Test func testsNeverTouchRealData() {
        #expect(AppEnvironment.usesMemoryOnly)
        #expect(PasswordStore.shared is MemoryPasswordStore)
        #expect(!ConnectionStore.storeURL.path.hasSuffix("Application Support/default.store"))
    }

    @Test func dataSurvivesReopening() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "new/Connections.store")
        do {
            let container = try ConnectionStore.open(at: url)
            container.mainContext.insert(ConnectionItem(name: "kept", host: "h"))
            try container.mainContext.save()
        }
        let reopened = try ConnectionStore.open(at: url)
        let items = try reopened.mainContext.fetch(FetchDescriptor<ConnectionItem>())
        #expect(items.map(\.name) == ["kept"])
    }

    @Test func unreadableStoreIsReportedNotDeleted() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Connections.store")
        let junk = Data(repeating: 7, count: 8192)
        try junk.write(to: url)
        #expect(throws: (any Error).self) { try ConnectionStore.open(at: url) }
        #expect(try Data(contentsOf: url) == junk)
    }

    @Test func importsLegacyConnectionsAndMovesPassword() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "default.store")
        let id = UUID()
        let hex = id.uuidString.replacingOccurrences(of: "-", with: "")
        makeDatabase(url, """
        CREATE TABLE ZCONNECTIONITEM (Z_PK INTEGER PRIMARY KEY, ZPORT INTEGER, ZISFAVORITE INTEGER, ZCREATEDAT TIMESTAMP,
          ZHOST VARCHAR, ZNAME VARCHAR, ZPASSWORD VARCHAR, ZTAGSRAW VARCHAR, ZID BLOB);
        INSERT INTO ZCONNECTIONITEM VALUES (1, 2222, 1, 100, 'h', 'n', 'test-pw', 'a,b', x'\(hex)');
        """)
        let before = try Data(contentsOf: url)
        let container = try memoryContext()
        let passwords = MemoryPasswordStore()
        #expect(try ConnectionStore.importLegacy(from: url, into: container.mainContext, passwords: passwords) == 1)
        #expect(try ConnectionStore.importLegacy(from: url, into: container.mainContext, passwords: passwords) == 0)

        let item = try #require(try container.mainContext.fetch(FetchDescriptor<ConnectionItem>()).first)
        #expect(item.host == "h" && item.port == 2222 && item.slot == 1 && item.tags == ["a", "b"])
        #expect(item.createdAt == Date(timeIntervalSinceReferenceDate: 100))
        #expect(try passwords.password(for: id) == "test-pw")
        #expect(try Data(contentsOf: url) == before)
    }

    @Test func importIgnoresOtherAppsDatabase() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "default.store")
        makeDatabase(url, "CREATE TABLE ZMAIL (A TEXT); INSERT INTO ZMAIL VALUES ('x');")
        let before = try Data(contentsOf: url)
        let container = try memoryContext()
        #expect(try ConnectionStore.importLegacy(from: url, into: container.mainContext, passwords: MemoryPasswordStore()) == 0)
        #expect(try Data(contentsOf: url) == before)
    }

    /// WAL 库关闭后，旁边可能没有 -wal 和 -shm；没关的最新内容还在 -wal 里。两种都要读得到。
    @Test func importsWALStoresAndSkipsBrokenOnes() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        func sql(_ host: String) -> String {
            """
            PRAGMA journal_mode=WAL;
            CREATE TABLE ZCONNECTIONITEM (ZHOST VARCHAR, ZID BLOB);
            INSERT INTO ZCONNECTIONITEM VALUES ('\(host)', x'\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))');
            """
        }
        let broken = folder.appending(path: "broken.store"), closed = folder.appending(path: "closed.store")
        let live = folder.appending(path: "live.store")
        try Data(repeating: 7, count: 8192).write(to: broken)
        makeDatabase(closed, sql("closed") + "PRAGMA wal_checkpoint(TRUNCATE);")
        for suffix in ["-wal", "-shm"] { try? FileManager.default.removeItem(atPath: closed.path + suffix) }
        var db: OpaquePointer?
        sqlite3_open(live.path, &db)
        defer { sqlite3_close(db) }
        #expect(sqlite3_exec(db, sql("live"), nil, nil, nil) == SQLITE_OK)

        let container = try memoryContext(), passwords = MemoryPasswordStore()
        #expect(!ConnectionStore.importLegacy(fromAll: [broken, closed, live], into: container.mainContext, passwords: passwords))
        #expect(ConnectionStore.importLegacy(fromAll: [closed, live], into: container.mainContext, passwords: passwords))
        let hosts = try container.mainContext.fetch(FetchDescriptor<ConnectionItem>()).map(\.host)
        #expect(hosts.sorted() == ["closed", "live"])
        #expect(!FileManager.default.fileExists(atPath: closed.path + "-wal"))
    }
}
