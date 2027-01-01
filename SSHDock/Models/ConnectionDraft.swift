// ConnectionDraft.swift
// SSHDock

import Foundation

/// 面板里正在填的内容。保存之前不碰真实数据。
struct ConnectionDraft: Equatable {
    enum Auth: String, CaseIterable, Identifiable {
        case standard = "默认", password = "密码", key = "私钥"
        var id: String { rawValue }
    }

    var address = ""
    var name = ""
    var auth = Auth.standard
    /// 新输入的密码，或私钥的口令；空表示不改
    var secret = ""
    var keyPath = ""
    var tags = ""
    var slot = 0
    var options = ""

    init() {}

    init(_ item: ConnectionItem, hasSecret: Bool) {
        address = item.sshAddress.text
        name = item.name
        keyPath = item.sshKeyPath ?? ""
        auth = !keyPath.isEmpty ? .key : hasSecret ? .password : .standard
        tags = item.tags.joined(separator: ", ")
        slot = item.slot
        options = item.sshOptions ?? ""
    }

    /// 粘贴了整条 ssh 命令时，把里面的私钥和其他参数分到各自的格子里。
    mutating func expandCommand() {
        guard SSHAddress.isCommand(address), let parsed = try? SSHAddress(parsing: address) else { return }
        address = parsed.text
        if let key = parsed.keyPath {
            auth = .key
            keyPath = key
        }
        if !parsed.options.isEmpty {
            options = ([options] + [ShellWords.join(parsed.options)]).filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    /// 检查并写进连接；出错时连接保持原样。
    func apply(to item: ConnectionItem) throws {
        var draft = self
        draft.expandCommand()
        let target = try SSHAddress(parsing: draft.address)
        let key = draft.keyPath.trimmingCharacters(in: .whitespaces)
        if draft.auth == .key, key.isEmpty { throw DraftError(message: "还没有选私钥文件") }

        let trial = ConnectionItem(
            name: "", host: target.host, user: target.user, port: target.port,
            sshKeyPath: draft.auth == .key ? key : nil, sshOptions: draft.options)
        _ = try SSHCommandGenerator.generateSSHArguments(for: trial)

        if item.sshAddress != trial.sshAddress { item.resolvedAddress = nil }
        item.host = trial.host
        item.user = trial.user
        item.port = trial.port
        item.sshKeyPath = trial.sshKeyPath
        let options = draft.options.trimmingCharacters(in: .whitespaces)
        item.sshOptions = options.isEmpty ? nil : options
        item.name = draft.name.trimmingCharacters(in: .whitespaces)
        item.tags = ConnectionItem.parseTags(draft.tags)
        item.slot = draft.slot
        item.updatedAt = Date()
    }

    var problem: String? {
        do {
            try apply(to: ConnectionItem(name: "", host: ""))
            return nil
        } catch { return error.localizedDescription }
    }
}

struct DraftError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
