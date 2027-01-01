// ConnectionFailure.swift
// SSHDock
//
// 终端打开以后，连没连上只有 ssh 知道。connect.sh 在它失败时再启动一次本程序（不出界面）：
// 认出原因，在终端里说一句，再告诉正在运行的 SSHDock，由它给出下一步。

import Foundation

/// 从 ssh 的报错里认出来的原因。认不出的不猜。
nonisolated enum ConnectionFailure: Equatable {
    case denied(keyOnly: Bool)
    case tooManyKeys
    case keyMissing(String)
    case keyTooOpen(String)
    case identityChanged(host: String, file: String?)
    case unknownHost
    case refused(port: String)
    case unreachable

    init?(log: String) {
        func first(_ pattern: String) -> [String]? {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines),
                  let match = regex.firstMatch(in: log, range: NSRange(log.startIndex..., in: log)) else { return nil }
            return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: log).map { String(log[$0]) } ?? "" }
        }
        if let host = first("Host key for (.+) has changed")?[0] {
            self = .identityChanged(host: host, file: first("^Offending .*key in (.+):\\d+\\s*$")?[0])
        } else if let path = first("^Permissions \\d+ for '(.+)' are too open")?[0] {
            self = .keyTooOpen(path)
        } else if log.contains("Too many authentication failures") {
            self = .tooManyKeys
        } else if let methods = first("Permission denied \\((.*)\\)\\.")?[0] {
            if let path = first("Identity file (.+) not accessible")?[0] { self = .keyMissing(path) }
            else { self = .denied(keyOnly: !methods.contains("password") && !methods.contains("keyboard-interactive")) }
        } else if log.contains("Could not resolve hostname") {
            self = .unknownHost
        } else if let port = first("port (\\d+): Connection refused")?[0] {
            self = .refused(port: port)
        } else if first("connect to host .*(timed out|No route to host|Host is down|unreachable)") != nil {
            self = .unreachable
        } else {
            return nil
        }
    }

    var reason: String {
        switch self {
        case .denied(keyOnly: true): "这台机器只接受私钥，现在的私钥没通过"
        case .denied: "用户名、密码或私钥没通过"
        case .tooManyKeys: "试的私钥太多，被服务器拒绝了。指定一把就好"
        case .keyMissing(let path): "找不到私钥文件 \(path)"
        case .keyTooOpen(let path): "别人也能读私钥 \(path)，ssh 不肯用"
        case .identityChanged: "它的身份变了。没重装过系统就先别连；重装过，清除旧记录再连"
        case .unknownHost: "找不到这个地址"
        case .refused(let port): "机器在，但 \(port) 端口没有开着的 SSH"
        case .unreachable: "没有回应。可能关机了、换了地址，或不在同一个网络"
        }
    }

    enum Step { case editLogin, editAddress, retry, copy(title: String, command: String) }

    var steps: [Step] {
        switch self {
        case .denied, .tooManyKeys, .keyMissing: [.editLogin]
        case .keyTooOpen(let path): [.copy(title: "复制修复命令", command: ShellWords.join(["chmod", "600", path]))]
        case .identityChanged(let host, let file):
            [.copy(title: "复制清除命令", command: ShellWords.join(["ssh-keygen", "-R", host] + (file.map { ["-f", $0] } ?? [])))]
        case .unknownHost: [.editAddress]
        case .refused, .unreachable: [.editAddress, .retry]
        }
    }
}

nonisolated enum FailureReport {
    private static let idKey = "SSHDOCK_FAILED_ID"
    private static let logKey = "SSHDOCK_FAILED_LOG"
    private static let name = Notification.Name("\(AppEnvironment.bundleID).connectionFailed")
    /// 试用时的数据目录不同，互不打扰
    private static var channel: String { AppEnvironment.dataDirectory.path }

    /// 让 ssh 在 connect.sh 里运行。找不到脚本就照常直接运行。
    static func watch(_ command: String, id: UUID) -> String {
        guard let script = Bundle.main.url(forResource: "connect", withExtension: "sh") else { return command }
        var words = ["/bin/sh", script.path, id.uuidString]
        if let dir = AppEnvironment.customDataDirectory {
            words = ["/usr/bin/env", "\(AppEnvironment.dataDirectoryKey)=\(dir)"] + words
        }
        return "\(ShellWords.join(words)) \(command)"
    }

    /// 由 connect.sh 启动时处理完就退出；否则什么都不做。
    static func runIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let id = env[idKey], let path = env[logKey] else { return }
        let log = String(decoding: (try? Data(contentsOf: URL(fileURLWithPath: path))) ?? Data(), as: UTF8.self).suffix(4000)
        if let failure = ConnectionFailure(log: String(log)) {
            FileHandle.standardError.write(Data("\nSSHDock：\(failure.reason)。\n".utf8))
            DistributedNotificationCenter.default().postNotificationName(
                name, object: channel, userInfo: ["id": id, "log": String(log)], deliverImmediately: true)
        }
        exit(0)
    }

    static func listen(_ handle: @escaping @MainActor (UUID, ConnectionFailure) -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: name, object: channel, queue: .main) { note in
            guard let id = (note.userInfo?["id"] as? String).flatMap(UUID.init(uuidString:)),
                  let failure = (note.userInfo?["log"] as? String).flatMap(ConnectionFailure.init(log:)) else { return }
            MainActor.assumeIsolated { handle(id, failure) }
        }
    }
}
