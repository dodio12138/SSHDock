// Backup.swift
// SSHDock
//
// 连接的备份：一个 JSON 文件，不含密码。自动备份和手动导出用同一种格式。

import Foundation

nonisolated struct ConnectionArchive: Codable, Equatable {
    struct Record: Codable, Equatable {
        var id: UUID
        var name: String
        var host: String
        var user: String?
        var port: Int
        var keyPath: String?
        var options: String?
        var tags: [String]
        var slot: Int
        var resolvedAddress: String?
        var lastUsedAt: Date?
        var createdAt: Date
        var updatedAt: Date
    }

    var version = 1
    var connections: [Record]

    init(connections: [Record]) { self.connections = connections }

    init(contentsOf url: URL) throws {
        struct Header: Decodable { let version: Int }
        let data = try Data(contentsOf: url)
        guard let header = try? JSONDecoder().decode(Header.self, from: data) else {
            throw DraftError(message: "这不是 SSHDock 的备份文件")
        }
        guard header.version == 1 else { throw DraftError(message: "这份备份来自更新的版本，请先升级 SSHDock") }
        do { self = try JSONDecoder().decode(Self.self, from: data) } catch {
            throw DraftError(message: "备份文件不完整")
        }
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// 只连了一下、没改内容的，不算变化
    func hasSameContent(as other: Self) -> Bool {
        func content(_ archive: Self) -> [Record] {
            archive.connections.map { var r = $0; r.lastUsedAt = nil; return r }.sorted { $0.id.uuidString < $1.id.uuidString }
        }
        return content(self) == content(other)
    }
}

extension ConnectionArchive.Record {
    @MainActor init(_ i: ConnectionItem) {
        self.init(id: i.id, name: i.name, host: i.host, user: i.user, port: i.port, keyPath: i.sshKeyPath, options: i.sshOptions,
                  tags: i.tags, slot: i.slot, resolvedAddress: i.resolvedAddress, lastUsedAt: i.lastUsedAt,
                  createdAt: i.createdAt, updatedAt: i.updatedAt)
    }

    @MainActor func makeItem() -> ConnectionItem {
        ConnectionItem(id: id, name: name, host: host, user: user, port: port, sshKeyPath: keyPath, sshOptions: options, tags: tags,
                       slot: (0...9).contains(slot) ? slot : 0, resolvedAddress: resolvedAddress, lastUsedAt: lastUsedAt,
                       createdAt: createdAt, updatedAt: updatedAt)
    }
}

/// 自动备份的文件夹。有改动的每一天留一份，记着那天最后的样子，只留最近 10 份。
/// 列表变空时不写：数据意外没了的时候，最后那份备份就是要找回的东西。
nonisolated struct BackupFolder {
    let url: URL
    static let keep = 10

    private var files: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("Connections-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// 最近一份读得出来的备份
    var latest: (day: String, archive: ConnectionArchive)? {
        for file in files {
            if let archive = try? ConnectionArchive(contentsOf: file), !archive.connections.isEmpty {
                return (String(file.deletingPathExtension().lastPathComponent.dropFirst("Connections-".count)), archive)
            }
        }
        return nil
    }

    func save(_ archive: ConnectionArchive, now: Date = Date()) throws {
        guard !archive.connections.isEmpty else { return }
        if let latest, latest.archive.hasSameContent(as: archive) { return }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let day = now.formatted(.iso8601.year().month().day().dateSeparator(.dash))
        try archive.write(to: url.appending(path: "Connections-\(day).json"))
        for old in files.dropFirst(Self.keep) { try? FileManager.default.removeItem(at: old) }
    }
}
