// BackupTests.swift
// SSHDockTests

import Testing
import AppKit
import SwiftData
@testable import SSHDock

@MainActor
struct BackupTests {

    /// 数据库先释放的话，再读里面的连接会崩溃
    private static var alive: [AppModel] = []

    private func model(_ items: [ConnectionItem], passwords: any PasswordStoring = MemoryPasswordStore(), folder: BackupFolder? = nil) throws -> AppModel {
        let container = try ModelContainer(for: ConnectionItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        items.forEach(container.mainContext.insert)
        try container.mainContext.save()
        let model = AppModel(container: container, passwords: passwords, backups: folder)
        model.open = { _, _ in }
        Self.alive.append(model)
        return model
    }

    private func temporary() -> URL { FileManager.default.temporaryDirectory.appending(path: "SSHDockTests-\(UUID().uuidString)") }
    private func names(_ folder: BackupFolder) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.url.path)) ?? []).sorted() }
    private func archive(_ items: [ConnectionItem]) -> ConnectionArchive { .init(connections: items.map { .init($0) }) }

    @Test func everyFieldSurvivesAndNoPassword() throws {
        let item = ConnectionItem(name: "机器人", host: "h", user: "u", port: 2222, sshKeyPath: "~/.ssh/k", sshOptions: "-A",
                                  tags: ["a", "b"], slot: 3, resolvedAddress: "u@1.2.3.4", lastUsedAt: Date())
        let passwords = MemoryPasswordStore(), folder = BackupFolder(url: temporary())
        defer { try? FileManager.default.removeItem(at: folder.url) }
        try passwords.save("top-secret", for: item.id)
        _ = try model([item], passwords: passwords, folder: folder)
        let file = folder.url.appending(path: try #require(names(folder).first))
        #expect(try !String(contentsOf: file, encoding: .utf8).contains("top-secret"))

        let other = try model([])
        other.restore(try ConnectionArchive(contentsOf: file))
        #expect(ConnectionArchive.Record(try #require(other.connections.first)) == ConnectionArchive.Record(item))
    }

    /// 数据没了也不能把备份冲掉，而且能一键找回来。
    @Test func emptyListNeverOverwritesBackup() throws {
        let folder = BackupFolder(url: temporary())
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let item = ConnectionItem(name: "n", host: "h")
        let first = try model([item], folder: folder)
        first.delete(item)
        #expect(folder.latest?.archive.connections.map(\.name) == ["n"])
        let wiped = try model([], folder: folder)
        wiped.restore(try #require(wiped.restorable).archive)
        #expect(wiped.connections.map(\.name) == ["n"] && wiped.restorable == nil)
    }

    @Test func oneFilePerChangedDayKeepsTen() throws {
        let folder = BackupFolder(url: temporary())
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let item = ConnectionItem(name: "0", host: "h")
        for day in 0..<12 {
            item.name = "\(day)"
            let date = Date(timeIntervalSince1970: 1_800_000_000 + Double(day) * 86400)
            try folder.save(archive([item]), now: date)
            item.lastUsedAt = date
            try folder.save(archive([item]), now: date.addingTimeInterval(86400 * 30))     // 只连过，不算改动
        }
        #expect(names(folder).count == 10 && folder.latest?.archive.connections.first?.name == "11")
    }

    @Test func importAddsOnlyWhatIsMissing() throws {
        let mine = ConnectionItem(name: "mine", host: "new", slot: 1)
        let model = try model([mine, ConnectionItem(name: "same", host: "s")])
        model.restore(archive([
            ConnectionItem(id: mine.id, name: "mine", host: "old"), ConnectionItem(name: "same", host: "s"),
            ConnectionItem(name: "added", host: "a", slot: 1)
        ]))
        #expect(model.connections.count == 3 && mine.host == "new" && mine.slot == 1)
        #expect(model.connections.first { $0.name == "added" }?.slot == 0)
        #expect(model.notice?.text == "已导入 1 条，跳过已有的 2 条")
    }

    @Test func badFilesChangeNothing() throws {
        let url = temporary()
        defer { try? FileManager.default.removeItem(at: url) }
        for text in ["{}", "[1]", #"{"version":2,"connections":[]}"#, #"{"version":1}"#] {
            try text.write(to: url, atomically: true, encoding: .utf8)
            #expect(throws: DraftError.self) { try ConnectionArchive(contentsOf: url) }
        }
        let model = try model([])
        model.restore(archive([ConnectionItem(name: "ok", host: "h"), ConnectionItem(name: "bad", host: "-oProxyCommand=x")]))
        #expect(model.connections.isEmpty && model.notice?.kind == .error)
    }

    @Test func duplicateCopiesLoginButNotShortcut() throws {
        let item = ConnectionItem(name: "node-01", host: "10.0.0.1", user: "u", tags: ["c"], slot: 1), passwords = MemoryPasswordStore()
        try passwords.save("pw", for: item.id)
        let model = try model([item], passwords: passwords)
        model.query = "node-01"
        model.duplicate(item)
        let copy = try #require(model.selection)
        #expect(copy.id != item.id && copy.name == "node-01 副本" && copy.slot == 0 && copy.tags == ["c"] && model.panel == .edit)
        #expect(try passwords.password(for: copy.id) == "pw" && item.slot == 1)
    }

    @Test func hotKeyNeedsModifierAndReadsWell() {
        #expect(HotKey(code: 1, modifiers: [], characters: "s") == nil && HotKey(code: 1, modifiers: .shift, characters: "s") == nil)
        #expect(HotKey(code: 1, modifiers: [.option, .control], characters: "s")?.label == "⌃⌥S")
        #expect(HotKey(code: 49, modifiers: [.option, .capsLock], characters: " ")?.label == "⌥空格")
    }

    /// 只检查语法，不运行。
    @Test func terminalScriptsCompile() throws {
        for source in [TerminalLauncher.iTermScript("ssh \"a\" \\b", tab: true), TerminalLauncher.iTermScript("ssh a", tab: false),
                       TerminalLauncher.terminalScript("ssh a")] {
            var error: NSDictionary?
            let script = try #require(NSAppleScript(source: source))
            let compiled = script.compileAndReturnError(&error)
            #expect(compiled, "\(error ?? [:])")
        }
    }
}
