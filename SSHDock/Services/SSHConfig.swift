// SSHConfig.swift
// SSHDock
//
// 只读 ~/.ssh/config，列出里面的主机。导入后仍用别名连接（ssh 别名），
// 所以跳板机、转发、通配规则等设置继续由 ssh 自己按配置文件处理，不在这里复制一份。

import Foundation

nonisolated struct SSHConfigHost: Identifiable, Hashable, Sendable {
    let alias: String
    /// 只用来显示和搜索
    let address: String
    var id: String { alias }
}

nonisolated enum SSHConfig {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ssh/config")
    }

    struct ReadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func hosts(in url: URL = defaultURL) throws -> [SSHConfigHost] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ReadError(message: "没有找到 \((url.path as NSString).abbreviatingWithTildeInPath)")
        }
        var blocks = [Block(patterns: ["*"])]
        try read(url, base: url.deletingLastPathComponent(), depth: 0, into: &blocks)

        var seen = Set<String>()
        return blocks.flatMap(\.patterns)
            .filter { !$0.isEmpty && !$0.contains(where: { "*?!".contains($0) }) && !$0.hasPrefix("-") && seen.insert($0).inserted }
            .map { alias in
                // ssh 的规则：从上往下，每项以先出现的为准
                func value(_ key: String) -> String? {
                    blocks.lazy.filter { $0.matches(alias) }.compactMap { $0.values[key] }.first
                }
                let host = value("hostname")?
                    .replacingOccurrences(of: "%h", with: alias)
                    .replacingOccurrences(of: "%%", with: "%") ?? alias
                let port = value("port").flatMap(Int.init) ?? 22
                return SSHConfigHost(alias: alias, address: SSHAddress(user: value("user"), host: host, port: port).text)
            }
    }

    // MARK: - 解析

    private struct Block {
        var patterns: [String]
        var values: [String: String] = [:]

        func matches(_ alias: String) -> Bool {
            var hit = false
            for pattern in patterns {
                let negated = pattern.hasPrefix("!")
                if fnmatch(negated ? String(pattern.dropFirst()) : pattern, alias, 0) == 0 {
                    if negated { return false }
                    hit = true
                }
            }
            return hit
        }
    }

    private static func read(_ url: URL, base: URL, depth: Int, into blocks: inout [Block]) throws {
        guard depth < 16 else { return }    // 和 ssh 一样的上限，防止互相包含
        let text: String
        do { text = try String(contentsOf: url, encoding: .utf8) } catch {
            throw ReadError(message: "读不了 \((url.path as NSString).abbreviatingWithTildeInPath)：\(error.localizedDescription)")
        }
        for line in text.split(whereSeparator: \.isNewline) {
            guard let (key, arguments) = parse(String(line)) else { continue }
            switch key {
            case "host":
                blocks.append(Block(patterns: arguments))
            case "match":
                // 条件可能要执行命令才知道，显示用不着，跳过整段；Match all 等于全部
                blocks.append(Block(patterns: arguments.map { $0.lowercased() } == ["all"] ? ["*"] : []))
            case "include":
                let outer = blocks[blocks.count - 1].patterns
                for path in arguments.flatMap({ expand($0, base: base) }) {
                    // 被包含的文件先沿用当前的 Host 条件
                    blocks.append(Block(patterns: outer))
                    try read(URL(fileURLWithPath: path), base: base, depth: depth + 1, into: &blocks)
                }
                blocks.append(Block(patterns: outer))
            default:
                if let value = arguments.first, blocks[blocks.count - 1].values[key] == nil {
                    blocks[blocks.count - 1].values[key] = value
                }
            }
        }
    }

    private static func parse(_ line: String) -> (String, [String])? {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
        let key = line.prefix { !$0.isWhitespace && $0 != "=" }
        var rest = line.dropFirst(key.count).drop(while: \.isWhitespace)
        if rest.hasPrefix("=") { rest = rest.dropFirst() }
        var words = (try? ShellWords.split(String(rest))) ?? []
        if let comment = words.firstIndex(where: { $0.hasPrefix("#") }) { words = Array(words[..<comment]) }
        return words.isEmpty ? nil : (key.lowercased(), words)
    }

    private static func expand(_ pattern: String, base: URL) -> [String] {
        let path: String
        if pattern.hasPrefix("~") { path = (pattern as NSString).expandingTildeInPath }
        else if pattern.hasPrefix("/") { path = pattern }
        else { path = base.appending(path: pattern).path }

        var result = glob_t()
        defer { globfree(&result) }
        guard glob(path, 0, nil, &result) == 0 else { return [] }
        return (0..<Int(result.gl_matchc)).compactMap { result.gl_pathv[$0].map { String(cString: $0) } }
    }
}
