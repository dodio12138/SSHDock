// SSHAddress.swift
// SSHDock

import Foundation

/// 一格地址能认出的东西：user@host:port、ssh://…、[IPv6]:port，或整条 ssh 命令。
nonisolated struct SSHAddress: Equatable {
    var user: String?
    var host: String
    var port = 22
    var keyPath: String?
    var options: [String] = []

    nonisolated enum ParseError: LocalizedError, Equatable {
        case empty, badPort(String), noHost, missingValue(String), remoteCommand(String), badQuotes

        var errorDescription: String? {
            switch self {
            case .empty: return "填写地址，例如 user@10.0.0.12"
            case .badPort(let p): return "端口「\(p)」不对，应在 1–65535 之间"
            case .noHost: return "没有找到主机名"
            case .missingValue(let f): return "\(f) 后面缺了内容"
            case .remoteCommand(let c): return "只保存连接，不保存后面的命令「\(c)」"
            case .badQuotes: return "引号没有成对"
            }
        }
    }

    init(user: String? = nil, host: String, port: Int = 22) {
        self.user = user
        self.host = host
        self.port = port
    }

    init(parsing text: String) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ParseError.empty }
        if Self.isCommand(text) {
            try self.init(command: text)
        } else {
            try self.init(destination: text)
        }
    }

    static func isCommand(_ text: String) -> Bool {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix { !$0.isWhitespace }
        return first == "ssh" || first.hasSuffix("/ssh")
    }

    // MARK: - user@host:port

    private init(destination text: String) throws {
        // 中文输入法打出来的是全角的 ：＠ 和 。
        let text = (text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text)
            .replacingOccurrences(of: "。", with: ".").replacingOccurrences(of: "｡", with: ".")
        var rest = Substring(text)
        if rest.lowercased().hasPrefix("ssh://") {
            rest = rest.dropFirst(6)
            if rest.hasSuffix("/") { rest = rest.dropLast() }
        }
        user = nil
        if let at = rest.lastIndex(of: "@") {
            let name = String(rest[..<at])
            user = name.isEmpty ? nil : name
            rest = rest[rest.index(after: at)...]
        }

        var portText: Substring?
        if rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
            host = String(rest[rest.index(after: rest.startIndex)..<close])
            let after = rest[rest.index(after: close)...]
            if after.hasPrefix(":") { portText = after.dropFirst() } else if !after.isEmpty { throw ParseError.noHost }
        } else if let colon = rest.firstIndex(of: ":"), rest[rest.index(after: colon)...].contains(":") == false {
            host = String(rest[..<colon])
            portText = rest[rest.index(after: colon)...]
        } else {
            host = String(rest)     // 没有端口，或没加方括号的 IPv6
        }
        guard !host.isEmpty else { throw ParseError.noHost }
        if let portText { port = try Self.port(String(portText)) }
    }

    // MARK: - ssh 命令

    private static let flagsWithValue = Set("BbcDEeFIiJLlmOoPpQRSWw")

    private init(command text: String) throws {
        let words: [String]
        do { words = Array(try ShellWords.split(text).dropFirst()) } catch { throw ParseError.badQuotes }

        var port: Int?, login: String?, key: String?, options: [String] = [], destination: String?
        var i = 0
        while i < words.count {
            let word = words[i]
            i += 1
            guard word.hasPrefix("-"), word.count > 1 else {
                // ssh 允许选项写在主机后面；再来一个词就是远程命令了
                if destination != nil { throw ParseError.remoteCommand(words[(i - 1)...].joined(separator: " ")) }
                destination = word
                continue
            }
            // 连写的开关（-vA）里，带值的那个只能在最后
            let letters = word.dropFirst()
            guard let index = letters.firstIndex(where: { Self.flagsWithValue.contains($0) }) else {
                options.append(word)
                continue
            }
            let flag = letters[index]
            var value = String(letters[letters.index(after: index)...])
            if value.isEmpty {
                guard i < words.count else { throw ParseError.missingValue("-\(flag)") }
                value = words[i]
                i += 1
            }
            if index > letters.startIndex { options.append("-" + letters[..<index]) }
            switch flag {
            case "p": port = try Self.port(value)
            case "l": login = value
            case "i" where key == nil: key = value
            default: options += ["-\(flag)", value]
            }
        }
        guard let destination else { throw ParseError.noHost }

        // ssh 命令里 host:22 不是端口写法，但 ssh:// 是；这里都按人的意思认
        try self.init(destination: destination)
        if let port { self.port = port }
        if let login { user = login }
        keyPath = key
        self.options = options
    }

    private static func port(_ text: String) throws -> Int {
        guard let value = Int(text), (1...65535).contains(value) else { throw ParseError.badPort(text) }
        return value
    }

    // MARK: - 显示

    var text: String {
        let wrapped = port != 22 && host.contains(":") ? "[\(host)]" : host
        let base = (user ?? "").isEmpty ? wrapped : "\(user!)@\(wrapped)"
        return port == 22 ? base : "\(base):\(port)"
    }
}

/// 按 shell 的引号规则拆词和加引号。
nonisolated enum ShellWords {
    struct UnbalancedQuotes: Error {}

    static func split(_ text: String) throws -> [String] {
        var result: [String] = []
        var current = ""
        var inToken = false
        var quote: Character?
        var escaping = false

        for ch in text {
            if escaping {
                if quote == "\"", ch != "\"", ch != "\\" { current.append("\\") }
                current.append(ch)
                escaping = false
            } else if ch == "\\", quote != "'" {
                escaping = true
                inToken = true
            } else if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "'" || ch == "\"" {
                quote = ch
                inToken = true
            } else if ch.isWhitespace {
                if inToken { result.append(current); current = ""; inToken = false }
            } else {
                current.append(ch)
                inToken = true
            }
        }
        guard quote == nil, !escaping else { throw UnbalancedQuotes() }
        if inToken { result.append(current) }
        return result
    }

    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 普通字符保持原样，命令才好读；有特殊字符才加引号。
    static func quoteIfNeeded(_ s: String) -> String {
        let safe = !s.isEmpty && s.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0)
                || "@%_+=:,./-~".unicodeScalars.contains($0)
        }
        return safe ? s : quote(s)
    }

    static func join(_ words: [String]) -> String { words.map(quoteIfNeeded).joined(separator: " ") }
}
