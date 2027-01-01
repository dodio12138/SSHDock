// SSHCommandGenerator.swift
// SSHDock

import Foundation

// MARK: - Errors

enum CommandGenerationError: Error, LocalizedError, Equatable {
    case emptyHost
    case invalidHost(String)
    case invalidUser(String)
    case invalidPort(Int)
    case invalidPath(String)
    case invalidOptions

    var errorDescription: String? {
        switch self {
        case .emptyHost: return "主机名不能为空"
        case .invalidHost(let h): return "主机名无效：\(h)"
        case .invalidUser(let u): return "用户名无效：\(u)"
        case .invalidPort(let p): return "端口号无效：\(p)（应在 1-65535 之间）"
        case .invalidPath(let p): return "路径无效：\(p)"
        case .invalidOptions: return "额外参数里的引号没有成对"
        }
    }
}

// MARK: - Generator

struct SSHCommandGenerator {

    /// 给人看、给人复制的命令，不含密码。
    static func generateSSHCommand(for item: ConnectionItem) throws -> String {
        let args = try generateSSHArguments(for: item)
        let home = FileManager.default.homeDirectoryForCurrentUser.path + "/"
        // 家目录写成 ~ 更短，也不带用户名；要加引号的路径里 ~ 不会展开，保持原样
        return ShellWords.join(["ssh"] + args.map {
            $0.hasPrefix(home) && ShellWords.quoteIfNeeded($0) == $0 ? "~/" + $0.dropFirst(home.count) : $0
        })
    }

    /// 交给终端执行的命令。有保存的密码时，让 ssh 通过 AskPass 向本程序要，命令里没有密码。
    static func generateLaunchCommand(
        for item: ConnectionItem,
        hasPassword: Bool,
        promptHost: String? = nil,
        helperPath: String = Bundle.main.executablePath ?? ""
    ) throws -> String {
        guard hasPassword, !helperPath.isEmpty else { return try generateSSHCommand(for: item) }

        var env = [
            "SSH_ASKPASS=\(helperPath)",
            "SSH_ASKPASS_REQUIRE=force",
            "\(AskPass.idKey)=\(item.id.uuidString)",
            "\(AskPass.hostKey)=\(promptHost ?? trimmed(item.host))"
        ]
        if let key = keyPath(item) { env.append("\(AskPass.identityKey)=\(key)") }
        if let dir = AppEnvironment.customDataDirectory {
            env.append("\(AppEnvironment.dataDirectoryKey)=\(dir)")
        }
        // 密码存错时只试一次，免得连续失败被服务器封禁。放在用户参数之后：ssh 以先出现的为准。
        let args = try generateSSHArguments(for: item, trailingOptions: ["-o", "NumberOfPasswordPrompts=1"])
        return ShellWords.join(["/usr/bin/env"] + env + ["/usr/bin/ssh"] + args)
    }

    static func generateSSHArguments(
        for item: ConnectionItem,
        trailingOptions: [String] = []
    ) throws -> [String] {
        try validate(item)
        var args: [String] = []
        if let key = keyPath(item) { args += ["-i", key] }
        if item.port != 22 { args += ["-p", "\(item.port)"] }
        args += try splitOptions(item.sshOptions ?? "")
        args += trailingOptions
        args.append(userHost(item))
        return args
    }

    // MARK: SCP

    static func generateSCPUploadCommand(
        for item: ConnectionItem,
        localPath: String,
        remotePath: String
    ) throws -> String {
        try validate(item)
        guard !localPath.isEmpty else { throw CommandGenerationError.invalidPath(localPath) }

        var args = ["scp"]
        if let key = keyPath(item) { args += ["-i", key] }
        if item.port != 22 { args += ["-P", "\(item.port)"] }
        args += [localPath, "\(userHost(item)):\(remotePath)"]
        return ShellWords.join(args)
    }

    // MARK: - Helpers

    static func userHost(_ item: ConnectionItem) -> String {
        let user = trimmed(item.user ?? "")
        let host = trimmed(item.host)
        return user.isEmpty ? host : "\(user)@\(host)"
    }

    private static func keyPath(_ item: ConnectionItem) -> String? {
        let path = trimmed(item.sshKeyPath ?? "")
        return path.isEmpty ? nil : expandTilde(path)
    }

    private static func trimmed(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func expandTilde(_ path: String) -> String {
        if path.hasPrefix("~/") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            return home + path.dropFirst(1)
        }
        return path
    }

    /// 拆开额外参数，之后逐个转义，避免里面的 ; 或 $() 被终端执行。
    static func splitOptions(_ text: String) throws -> [String] {
        do { return try ShellWords.split(text) } catch { throw CommandGenerationError.invalidOptions }
    }

    /// 别名在 ssh config 里可能指向别的主机名，而密码提示里写的是实际主机名。问 ssh 自己最准。
    @concurrent nonisolated static func actualHost(sshArguments: [String]) async -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = ["-G"] + sshArguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self)
            .split(separator: "\n").first { $0.hasPrefix("hostname ") }
            .map { String($0.dropFirst("hostname ".count)) }
    }

    // MARK: - Validation

    static func validate(_ item: ConnectionItem) throws {
        let host = trimmed(item.host)
        guard !host.isEmpty else { throw CommandGenerationError.emptyHost }
        guard isPlainWord(host) else { throw CommandGenerationError.invalidHost(host) }
        let user = trimmed(item.user ?? "")
        guard user.isEmpty || isPlainWord(user) else { throw CommandGenerationError.invalidUser(user) }
        guard (1...65535).contains(item.port) else {
            throw CommandGenerationError.invalidPort(item.port)
        }
    }

    /// 以 - 开头会被 ssh 当成选项；空白和控制字符不可能出现在主机名或用户名里。
    private static func isPlainWord(_ s: String) -> Bool {
        !s.hasPrefix("-") && !s.unicodeScalars.contains {
            CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
        }
    }
}
