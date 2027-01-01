// PasswordTests.swift
// SSHDockTests

import Testing
import Foundation
@testable import SSHDock

@MainActor
struct PasswordTests {

    /// 真的读写一次钥匙串，用单独的服务名，结束时删掉。
    @Test func keychainRoundTrip() throws {
        let store = KeychainPasswordStore(service: "levyflight.SSHDock.tests.\(UUID().uuidString)")
        let id = UUID()
        defer { try? store.delete(id) }
        #expect(!store.contains(id))
        try store.save("first", for: id)
        try store.save("第二个 $[\"\\", for: id)
        #expect(store.contains(id))
        #expect(try store.password(for: id) == "第二个 $[\"\\")
        try store.delete(id)
        #expect(!store.contains(id))
        try store.delete(id)
    }

    @Test(arguments: [
        ("root@10.0.0.1's password: ", true),
        ("(root@10.0.0.1) Password:", true),
        ("root@jump.example's password: ", false),          // 跳板机
        ("(root@jump.example) Password for root@10.0.0.1:", false),
        ("(root@10.0.0.1) Verification code: ", false),
        ("Are you sure you want to continue connecting (yes/no/[fingerprint])? ", false),
        ("Enter passphrase for key '/k/id': ", false)
    ])
    func savedPasswordOnlyAnswersItsOwnPrompt(_ prompt: String, _ expected: Bool) {
        #expect(AskPass.wantsSavedPassword(prompt: prompt, host: "10.0.0.1", identity: nil) == expected)
    }

    /// 用私钥登录时存的是口令：不能拿去回答服务器要的密码。
    @Test(arguments: [
        ("Enter passphrase for key '/k/id': ", true),
        ("Enter passphrase for key '/k/other': ", false),
        ("root@10.0.0.1's password: ", false)
    ])
    func savedPassphraseOnlyAnswersItsOwnKey(_ prompt: String, _ expected: Bool) {
        #expect(AskPass.wantsSavedPassword(prompt: prompt, host: "10.0.0.1", identity: "/k/id") == expected)
    }
}
