// PasswordStore.swift
// SSHDock
//
// 密码只存在钥匙串里，用连接的 UUID 对应，不进数据库。

import Foundation
import Security

nonisolated protocol PasswordStoring: Sendable {
    /// 只查有没有，不读取内容。
    func contains(_ id: UUID) -> Bool
    func password(for id: UUID) throws -> String?
    func save(_ password: String, for id: UUID) throws
    func delete(_ id: UUID) throws
}

nonisolated enum PasswordStore {
    static let shared: any PasswordStoring = AppEnvironment.usesMemoryOnly
        ? MemoryPasswordStore()
        : KeychainPasswordStore(service: AppEnvironment.keychainService)
}

nonisolated struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? {
        let detail = SecCopyErrorMessageString(status, nil) as String? ?? "错误 \(status)"
        return "钥匙串操作失败：\(detail)"
    }
}

nonisolated struct KeychainPasswordStore: PasswordStoring {
    let service: String

    private func query(_ id: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: service,
         kSecAttrAccount: id.uuidString]
    }

    func contains(_ id: UUID) -> Bool {
        var q = query(id)
        q[kSecReturnAttributes] = true
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    func password(for id: UUID) throws -> String? {
        var q = query(id)
        q[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError(status: status)
        }
        return String(data: data, encoding: .utf8)
    }

    func save(_ password: String, for id: UUID) throws {
        let data = Data(password.utf8)
        var status = SecItemUpdate(query(id) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(id)
            q[kSecValueData] = data
            q[kSecAttrLabel] = "SSHDock"
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func delete(_ id: UUID) throws {
        let status = SecItemDelete(query(id) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }
}

nonisolated final class MemoryPasswordStore: PasswordStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: String] = [:]

    func contains(_ id: UUID) -> Bool { lock.withLock { values[id] != nil } }
    func password(for id: UUID) throws -> String? { lock.withLock { values[id] } }
    func save(_ password: String, for id: UUID) throws { lock.withLock { values[id] = password } }
    func delete(_ id: UUID) throws { lock.withLock { values[id] = nil } }
}
