// ConnectionItem.swift
// SSHDock

import Foundation
import SwiftData

/// SwiftData model that represents a saved SSH connection entry.
///
/// 只存连接信息和私钥路径。密码在钥匙串里（见 PasswordStore），不要加到这里。
@Model
final class ConnectionItem: Identifiable {
    @Attribute(.unique) var id: UUID

    /// Display name for the connection (e.g. "Web Server")
    var name: String

    /// Hostname or IP (required)
    var host: String

    /// Optional user (e.g. "ubuntu")
    var user: String?

    /// SSH port (default 22)
    var port: Int

    /// Path to private key file (e.g. "~/.ssh/id_ed25519")
    var sshKeyPath: String?

    /// Additional raw ssh options (advanced users)
    var sshOptions: String?

    /// 逗号分隔字符串存储，底层 CoreData 兼容
    var tagsRaw: String

    /// 便捷计算属性，供 UI 和业务层使用
    var tags: [String] {
        get { Self.parseTags(tagsRaw) }
        set { tagsRaw = newValue.joined(separator: ",") }
    }

    static func parseTags(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { ",，".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var displayName: String { name.isEmpty ? host : name }

    /// 列表里显示的地址；从 ssh config 导入的显示实际地址，而不是别名
    var address: String { resolvedAddress ?? sshAddress.text }

    /// 连接时真正使用的地址
    var sshAddress: SSHAddress { SSHAddress(user: user, host: host, port: port) }

    /// 从 ssh config 导入时记下的实际地址，只用来显示和搜索
    var resolvedAddress: String?

    /// 固定在最前，并用 ⌘1–⌘9 连接；0 表示没有固定
    var slot: Int = 0

    /// Last used timestamp
    var lastUsedAt: Date?

    /// Creation timestamp
    var createdAt: Date

    /// Last updated timestamp
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        host: String,
        user: String? = nil,
        port: Int = 22,
        sshKeyPath: String? = nil,
        sshOptions: String? = nil,
        tags: [String] = [],
        slot: Int = 0,
        resolvedAddress: String? = nil,
        lastUsedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.user = user
        self.port = port
        self.sshKeyPath = sshKeyPath
        self.sshOptions = sshOptions
        self.tagsRaw = tags.joined(separator: ",")
        self.slot = slot
        self.resolvedAddress = resolvedAddress
        self.lastUsedAt = lastUsedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
