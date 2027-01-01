// FailureTests.swift
// SSHDockTests
//
// 报错原文取自 OpenSSH 9.9 的真实输出。

import Testing
import Foundation
import SwiftData
@testable import SSHDock

@MainActor
struct FailureTests {

    @Test func recognisesRealMessages() {
        let cases: [(String, ConnectionFailure?)] = [
            ("x@127.0.0.1: Permission denied (password).", .denied(keyOnly: false)),
            ("x@h: Permission denied (publickey).", .denied(keyOnly: true)),
            ("Warning: Identity file /no/key not accessible: No such file or directory.\nx@h: Permission denied (publickey,password).", .keyMissing("/no/key")),
            ("Permissions 0644 for '/a b/key' are too open.\nx@h: Permission denied (publickey).", .keyTooOpen("/a b/key")),
            ("Received disconnect from 1.2.3.4 port 22:2: Too many authentication failures", .tooManyKeys),
            ("Offending ED25519 key in /tmp/khx:1\nHost key for [127.0.0.1]:22622 has changed and you have requested strict checking.\nHost key verification failed.",
             .identityChanged(host: "[127.0.0.1]:22622", file: "/tmp/khx")),
            ("ssh: Could not resolve hostname nope.invalid: nodename nor servname provided, or not known", .unknownHost),
            ("ssh: connect to host 127.0.0.1 port 1: Connection refused", .refused(port: "1")),
            ("ssh: connect to host 192.0.2.1 port 22: Operation timed out", .unreachable),
            ("ssh: connect to host 192.0.2.1 port 22: No route to host\r\n", .unreachable),
            ("client_loop: send disconnect: Broken pipe", nil),      // 用到一半断开，不算没连上
            ("Host key verification failed.", nil),                  // 自己回答了 no
            ("", nil),
        ]
        for (log, expected) in cases { #expect(ConnectionFailure(log: log) == expected, "\(log)") }
    }

    @Test func clearCommandIsQuoted() {
        guard case .copy(_, let command)? = ConnectionFailure.identityChanged(host: "[h]:22; rm x", file: nil).steps.first else { Issue.record("没有命令"); return }
        #expect(command == "ssh-keygen -R '[h]:22; rm x'")
    }

    /// 在假的 App 目录里真的跑一遍 connect.sh
    private func run(_ command: String) throws -> (code: Int32, error: String, report: String?, leftovers: [String]) {
        let root = FileManager.default.temporaryDirectory.appending(path: "connect \(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for folder in ["Resources", "MacOS", "tmp"] {
            try FileManager.default.createDirectory(at: root.appending(path: folder), withIntermediateDirectories: true)
        }
        let script = root.appending(path: "Resources/connect.sh"), helper = root.appending(path: "MacOS/SSHDock")
        try FileManager.default.copyItem(at: try #require(Bundle.main.url(forResource: "connect", withExtension: "sh")), to: script)
        try "#!/bin/sh\n{ echo \"$SSHDOCK_FAILED_ID\"; cat \"$SSHDOCK_FAILED_LOG\"; } > \"\(root.path)/report\"\n".write(to: helper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script.path, "ID", "/bin/sh", "-c", command]
        process.environment = ["TMPDIR": root.appending(path: "tmp").path, "PATH": "/usr/bin:/bin"]
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let error = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (process.terminationStatus, error, try? String(contentsOf: root.appending(path: "report"), encoding: .utf8),
                try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "tmp").path))
    }

    @Test func scriptReportsOnlyConnectionFailures() throws {
        let failed = try run("echo boom >&2; exit 255")
        #expect(failed.code == 255 && failed.error == "boom\n" && failed.report == "ID\nboom\n" && failed.leftovers.isEmpty)
        let other = try run("echo note >&2; exit 3")
        #expect(other.code == 3 && other.error == "note\n" && other.report == nil && other.leftovers.isEmpty)
    }

    private func makeModel(_ items: [ConnectionItem]) throws -> AppModel {
        let container = try ModelContainer(for: ConnectionItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        items.forEach(container.mainContext.insert)
        try container.mainContext.save()
        let model = AppModel(container: container, passwords: MemoryPasswordStore())
        model.open = { _, _ in }
        return model
    }

    @Test func failureLeadsToTheRightField() async throws {
        let a = ConnectionItem(name: "a", host: "a.test"), b = ConnectionItem(name: "b", host: "b.test")
        let model = try makeModel([a, b])
        model.query = "b.test"
        model.connectionFailed(a.id, .unreachable)
        let notice = try #require(model.notice)
        #expect(notice.kind == .error && notice.actions.map(\.title) == ["改地址", "再试一次"])
        notice.actions[0].run()
        #expect(model.selection === a && model.panel == .edit && model.focusField == .address && model.query.isEmpty)
        #expect(model.failures[a.id] != nil)
        await model.launch(a)
        #expect(model.failures.isEmpty)
    }

    /// 删除还能撤销时，不抢那条提示
    @Test func failureKeepsUndo() throws {
        let a = ConnectionItem(name: "a", host: "a.test"), b = ConnectionItem(name: "b", host: "b.test")
        let model = try makeModel([a, b])
        model.delete(b)
        model.connectionFailed(a.id, .unknownHost)
        #expect(model.notice?.actions.first?.title == "撤销" && model.failures[a.id] == .unknownHost)
        model.notice?.actions.first?.run()
        #expect(model.connections.count == 2)
    }

    @Test func movingPinnedKeepsTheSameDigits() throws {
        let items = [1, 2, 4, 7].map { ConnectionItem(name: "n\($0)", host: "h\($0).test", tags: $0 == 2 ? [] : ["x"], slot: $0) }
        let model = try makeModel(items + [ConnectionItem(name: "free", host: "f.test")])
        func order() -> [String] { model.connections.filter { $0.slot > 0 }.map { "\($0.name)=\($0.slot)" } }
        model.movePinned(items[3], to: 0, in: model.connections.filter { $0.slot > 0 })
        #expect(order() == ["n7=1", "n1=2", "n2=4", "n4=7"])
        model.movePinned(items[3], by: -1)      // 已经在最前
        #expect(order() == ["n7=1", "n1=2", "n2=4", "n4=7"])
        model.movePinned(items[3], by: 1)
        #expect(order() == ["n1=1", "n7=2", "n2=4", "n4=7"])
        model.tag = "x"                         // 看不到 n2 时，把 n4 挪到 n7 前面
        model.movePinned(items[2], by: -1)
        #expect(order() == ["n1=1", "n4=2", "n7=4", "n2=7"])
        #expect(model.connections.last?.slot == 0)
    }
}
