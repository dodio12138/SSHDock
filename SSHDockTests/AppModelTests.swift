// AppModelTests.swift
// SSHDockTests

import Testing
import Foundation
import SwiftData
@testable import SSHDock

@MainActor
struct AppModelTests {

    private final class FailingPasswords: PasswordStoring {
        struct Failure: Error {}
        func password(for id: UUID) throws -> String? { nil }
        func save(_ password: String, for id: UUID) throws { throw Failure() }
        func delete(_ id: UUID) throws {}
        func contains(_ id: UUID) -> Bool { false }
    }

    private func make(_ items: [ConnectionItem], passwords: any PasswordStoring = MemoryPasswordStore()) throws -> AppModel {
        let container = try ModelContainer(for: ConnectionItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        items.forEach(container.mainContext.insert)
        try container.mainContext.save()
        let model = AppModel(container: container, passwords: passwords)
        model.open = { _, _ in }
        return model
    }

    private func edit(_ model: AppModel, _ item: ConnectionItem, _ change: (inout ConnectionDraft) -> Void) {
        var draft = model.draft(for: item)
        change(&draft)
        model.setDraft(draft, for: item)
    }

    // MARK: 列表

    @Test func pinnedFirstThenRecent() throws {
        let model = try make([
            ConnectionItem(name: "never", host: "a"),
            ConnectionItem(name: "old", host: "b", lastUsedAt: Date(timeIntervalSince1970: 1)),
            ConnectionItem(name: "new", host: "c", lastUsedAt: Date()),
            ConnectionItem(name: "two", host: "d", slot: 2), ConnectionItem(name: "one", host: "e", slot: 1)
        ])
        #expect(model.visible.map(\.name) == ["one", "two", "new", "old", "never"])
    }

    @Test func searchLooksEverywhere() throws {
        let model = try make([
            ConnectionItem(name: "Robot", host: "10.0.0.12", user: "ubuntu", port: 2222, tags: ["lab"]),
            ConnectionItem(name: "Web", host: "web", tags: ["lab"], resolvedAddress: "root@1.2.3.4")
        ])
        for query in ["ubuntu", "2222", "lab rob", "ROBOT"] { #expect(model.matches(query).map(\.name) == ["Robot"]) }
        #expect(model.matches("1.2.3").map(\.name) == ["Web"])
        let chinese = try make([ConnectionItem(name: "实验室机器人", host: "h"), ConnectionItem(name: "绿地", host: "h")])
        #expect(chinese.matches("jiqi").map(\.name) == ["实验室机器人"] && chinese.matches("机器").count == 1)
        model.query = "web"
        #expect(model.selection?.name == "Web")     // 第一个结果自动选中，回车就连它
        model.tag = "none"
        #expect(model.visible.isEmpty && model.selection == nil)
    }

    // MARK: 连接

    /// 审计第一条：改了端口和密码马上点连接，必须用新值。
    @Test func launchUsesUnsavedEdits() async throws {
        let item = ConnectionItem(name: "n", host: "127.0.0.1", user: "u")
        let passwords = MemoryPasswordStore()
        let model = try make([item], passwords: passwords)
        var commands: [String] = []
        model.open = { command, _ in commands.append(command) }
        edit(model, item) { $0.address = "u@127.0.0.1:2222"; $0.auth = .password; $0.secret = "pw-test" }
        await model.launch(item)
        #expect(commands.count == 1)
        #expect(commands.first?.contains("-p 2222") == true && commands.first?.contains("SSH_ASKPASS=") == true)
        #expect(commands.first?.contains("pw-test") == false)
        #expect(item.port == 2222 && item.lastUsedAt != nil && model.drafts.isEmpty)
        #expect(try passwords.password(for: item.id) == "pw-test")
    }

    @Test func invalidEditBlocksLaunchAndSaysWhy() async throws {
        let item = ConnectionItem(name: "n", host: "h")
        let model = try make([item])
        var launched = false
        model.open = { _, _ in launched = true }
        edit(model, item) { $0.address = "h:99999" }
        await model.launch(item)
        #expect(!launched && item.port == 22 && model.notice?.kind == .error && model.drafts[item.id] != nil)
    }

    @Test func doubleLaunchOpensOnce() async throws {
        let item = ConnectionItem(name: "n", host: "h")
        let model = try make([item])
        var count = 0
        model.open = { _, _ in count += 1; try await Task.sleep(for: .milliseconds(50)) }
        async let first = model.launch(item)
        async let second = model.launch(item)
        _ = await (first, second)
        #expect(count == 1)
    }

    @Test func failedLaunchOffersWayOut() async throws {
        let item = ConnectionItem(name: "n", host: "h")
        let model = try make([item])
        model.open = { _, _ in throw TerminalLaunchError(needsPermission: true, message: "x") }
        #expect(await model.launch(item, in: .terminal) == false)
        #expect(model.notice?.actions.map(\.title) == ["打开系统设置", "复制命令"])
        #expect(item.lastUsedAt == nil)
    }

    // MARK: 编辑

    @Test func draftsStayUntilSavedOrReverted() throws {
        let a = ConnectionItem(name: "a", host: "a"), b = ConnectionItem(name: "b", host: "b")
        let model = try make([a, b])
        edit(model, a) { $0.name = "changed" }
        model.select(b)
        #expect(a.name == "a" && model.draft(for: a).name == "changed" && model.hasUnsavedWork)
        model.revert(a)
        #expect(model.draft(for: a).name == "a" && !model.hasUnsavedWork)
        edit(model, a) { $0.name = "a" }
        #expect(model.drafts.isEmpty)
    }

    @Test func passwordFailureKeepsOldValues() throws {
        let item = ConnectionItem(name: "n", host: "old", slot: 1), other = ConnectionItem(name: "o", host: "o", slot: 2)
        let model = try make([item, other], passwords: FailingPasswords())
        edit(model, item) { $0.address = "new"; $0.slot = 2; $0.auth = .password; $0.secret = "x" }
        #expect(!model.save(item))
        #expect(item.host == "old" && item.slot == 1 && other.slot == 2)
        #expect(model.draft(for: item).address == "new" && model.notice?.kind == .error)
        model.newDraft.address = "another"
        model.newDraft.auth = .password
        model.newDraft.secret = "x"
        #expect(!model.addNew() && model.newDraft.address == "another")
        model.reload()
        #expect(model.connections.count == 2)
    }

    @Test func slotsSwap() throws {
        let a = ConnectionItem(name: "a", host: "a", slot: 1), b = ConnectionItem(name: "b", host: "b", slot: 2)
        let model = try make([a, b])
        edit(model, a) { $0.slot = 2 }
        #expect(model.save(a) && a.slot == 2 && b.slot == 1)
    }

    @Test func changingLoginMethodDropsOldSecret() throws {
        let item = ConnectionItem(name: "n", host: "h"), passwords = MemoryPasswordStore()
        try passwords.save("old", for: item.id)
        let model = try make([item], passwords: passwords)
        edit(model, item) { $0.name = "renamed" }
        #expect(model.save(item) && passwords.contains(item.id))
        edit(model, item) { $0.auth = .key; $0.keyPath = "~/.ssh/id" }
        #expect(model.save(item) && !passwords.contains(item.id) && item.sshKeyPath == "~/.ssh/id")
    }

    @Test func pastedCommandFillsForm() {
        var draft = ConnectionDraft()
        draft.address = "ssh -A -i ~/.ssh/k -p 2222 root@h"
        draft.expandCommand()
        #expect(draft.address == "root@h:2222" && draft.auth == .key && draft.keyPath == "~/.ssh/k" && draft.options == "-A")
    }

    // MARK: 删除

    @Test func deleteCanBeUndoneWithPassword() throws {
        let item = ConnectionItem(name: "n", host: "h", slot: 1), id = item.id, passwords = MemoryPasswordStore()
        try passwords.save("pw", for: id)
        let model = try make([item, ConnectionItem(name: "z", host: "z")], passwords: passwords)
        model.delete(item)
        #expect(model.connections.map(\.name) == ["z"] && model.selection?.name == "z" && passwords.contains(id))
        model.notice?.actions.first?.run()
        #expect(model.connections.first?.id == id && model.connections.first?.slot == 1 && model.selection?.id == id)
        #expect(passwords.contains(id))

        model.delete(try #require(model.selection))
        model.dismissNotice()
        #expect(!passwords.contains(id))
    }

    @Test func undoManagerRestoresOnce() throws {
        let item = ConnectionItem(name: "n", host: "h")
        let model = try make([item])
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.undoManager = undo
        undo.beginUndoGrouping()
        model.delete(item)
        undo.endUndoGrouping()
        let action = model.notice?.actions.first
        undo.undo()
        action?.run()
        #expect(model.connections.count == 1)
    }

    // MARK: 导入

    @Test func importsAliasesOnce() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "SSHDockTests-\(UUID().uuidString)")
        try "Host robot\n HostName 10.0.0.12\n User u\n Port 2222\nHost web\n".write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = try make([])
        model.configURL = url
        model.beginImport()
        #expect(model.importSelection == ["robot", "web"])
        model.importSelection = ["robot"]
        model.importSelected()
        let item = try #require(model.connections.first)
        #expect(model.command(for: item) == "ssh robot" && item.address == "u@10.0.0.12:2222" && model.panel == .closed)
        model.beginImport()
        #expect(model.importSelection == ["web"])      // 已经有的不再勾上
        #expect(model.isImported(model.importHosts[0]))

        // 只改名字，别名和显示地址都留着；改了地址才算脱离配置文件
        edit(model, item) { $0.name = "R" }
        #expect(model.save(item) && item.resolvedAddress != nil)
        edit(model, item) { $0.address = "other" }
        #expect(model.save(item) && item.address == "other")
    }
}
