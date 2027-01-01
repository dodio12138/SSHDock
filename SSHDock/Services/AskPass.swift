// AskPass.swift
// SSHDock
//
// ssh 需要密码时，会用 SSH_ASKPASS 把本程序当作小助手再启动一次（不出界面）。
// 助手从钥匙串取密码，直接交给 ssh：密码不进命令行、脚本、剪贴板和终端历史。
// 认不出的提示（主机指纹、验证码、跳板机的密码）一律转给终端前的人回答。

import Foundation
import Darwin

nonisolated enum AskPass {
    static let idKey = "SSHDOCK_ASKPASS_ID"
    static let hostKey = "SSHDOCK_ASKPASS_HOST"
    static let identityKey = "SSHDOCK_ASKPASS_IDENTITY"

    /// 以助手身份启动时处理完就退出；否则什么都不做。
    static func runIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let rawID = env[idKey] else { return }
        // 只回应系统自带的 ssh，别的程序不能借这个入口取密码
        guard let id = UUID(uuidString: rawID), parentPath() == "/usr/bin/ssh" else { exit(1) }

        let prompt = CommandLine.arguments.dropFirst().first ?? ""
        if env["SSH_ASKPASS_PROMPT"] == "none" {
            FileHandle.standardError.write(Data((prompt + "\n").utf8))
            exit(0)
        }

        if wantsSavedPassword(prompt: prompt, host: env[hostKey] ?? "", identity: env[identityKey]) {
            do {
                if let saved = try PasswordStore.shared.password(for: id) { reply(saved) }
            } catch {
                FileHandle.standardError.write(Data("SSHDock：\(error.localizedDescription)\n".utf8))
            }
        }
        guard let typed = askInTerminal(prompt) else { exit(1) }
        reply(typed)
    }

    /// 用私钥登录时，保存的是口令，只回答这把私钥；否则是密码，只回答这台主机。
    static func wantsSavedPassword(prompt: String, host: String, identity: String?) -> Bool {
        let text = prompt.lowercased()
        if let identity, !identity.isEmpty {
            return text.contains("passphrase for key") && prompt.contains("'\(identity)'")
        }
        let host = host.lowercased()
        guard !host.isEmpty, text.contains("password:") else { return false }
        if text.contains("@\(host)'s password:") { return true }
        // keyboard-interactive：提示前面带「(用户@主机) 」
        guard text.hasPrefix("("), let close = text.firstIndex(of: ")") else { return false }
        return text[..<close].hasSuffix("@\(host)")
    }

    private static func reply(_ answer: String) -> Never {
        FileHandle.standardOutput.write(Data((answer + "\n").utf8))
        exit(0)
    }

    private static func askInTerminal(_ prompt: String) -> String? {
        var buffer = [CChar](repeating: 0, count: 1024)
        let echo = prompt.contains("yes/no") || prompt.contains("'yes'")
        let flags = RPP_REQUIRE_TTY | (echo ? RPP_ECHO_ON : RPP_ECHO_OFF)
        guard readpassphrase(prompt, &buffer, buffer.count, flags) != nil else { return nil }
        return String(cString: buffer)
    }

    private static func parentPath() -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(getppid(), &buffer, UInt32(buffer.count)) > 0 else { return "" }
        return String(cString: buffer)
    }
}
