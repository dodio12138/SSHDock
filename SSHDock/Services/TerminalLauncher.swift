// TerminalLauncher.swift
// SSHDock

import Foundation

enum PreferredTerminal: String, CaseIterable, Identifiable {
    case terminal = "Terminal"
    case iterm    = "iTerm"
    case custom   = "自定义"

    var id: String { rawValue }
    var displayName: String { rawValue }
}

nonisolated struct TerminalLaunchError: LocalizedError {
    var needsPermission = false
    let message: String
    var errorDescription: String? { message }
}

struct TerminalLauncher {

    static func launch(command: String, preferred: PreferredTerminal, customAppName: String, iTermTab: Bool) async throws {
        // 先清屏，窗口里只留 ssh 自己的输出
        let line = "clear; \(command)"
        switch preferred {
        case .terminal: try await runAppleScript(terminalScript(line))
        case .iterm:    try await runAppleScript(iTermScript(line, tab: iTermTab))
        case .custom:   try await openInCustomApp(customAppName, command: command)
        }
    }

    // MARK: - Terminal / iTerm

    static func terminalScript(_ command: String) -> String {
        """
        tell application "Terminal"
            activate
            do script \(appleScriptEscape(command))
        end tell
        """
    }

    /// iTerm 没开时，启动会自带一个窗口，直接用它，免得旁边多出一个空的。
    /// 那个窗口也可能是恢复出来的旧会话，所以只用几秒内刚开的。
    static func iTermScript(_ command: String, tab: Bool) -> String {
        """
        set wasRunning to application "iTerm" is running
        set ready to false
        tell application "iTerm"
            activate
            if wasRunning then
                if \(tab) and (count of windows) > 0 then
                    tell current window to create tab with default profile
                    set ready to true
                end if
            else
                repeat 20 times
                    if (count of windows) > 0 then exit repeat
                    delay 0.1
                end repeat
                if (count of windows) = 1 then
                    set device to tty of current session of current window
                    tell me to set ready to isNew(device)
                end if
            end if
            if not ready then create window with default profile
            tell current session of current window
                write text \(appleScriptEscape(command))
            end tell
        end tell

        on isNew(device)
            try
                set ages to do shell script "/bin/ps -o etime= -t " & quoted form of device
                return ages is not "" and (do shell script "echo " & quoted form of ages & " | /usr/bin/grep -cv '00:0[0-9]$' || true") is "0"
            on error
                return false
            end try
        end isNew
        """
    }

    static func appleScriptEscape(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    // MARK: - 其他终端

    /// 其他终端没有统一的脚本接口，但大多能打开 .command 文件。文件里没有密码，运行时先删掉自己。
    private static func openInCustomApp(_ name: String, command: String) async throws {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw TerminalLaunchError(message: "还没有在设置里填写终端应用的名称") }

        let file = FileManager.default.temporaryDirectory
            .appending(path: "SSHDock-\(UUID().uuidString).command")
        let script = "#!/bin/zsh -l\nrm -f -- \"$0\"\nclear\n\(command)\n"
        let created = FileManager.default.createFile(
            atPath: file.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700])
        guard created else { throw TerminalLaunchError(message: "无法写入启动文件") }
        do {
            try await run("/usr/bin/open", ["-a", name, file.path])
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    // MARK: - 执行

    private static func runAppleScript(_ source: String) async throws {
        do {
            try await run("/usr/bin/osascript", ["-e", source])
        } catch let error as TerminalLaunchError where error.message.contains("-1743") {
            throw TerminalLaunchError(needsPermission: true, message: "macOS 没允许 SSHDock 控制终端")
        }
    }

    private static func run(_ path: String, _ arguments: [String]) async throws {
        let process = Process()
        let errorPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errorPipe

        let status: Int32 = try await withCheckedThrowingContinuation { cont in
            process.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                cont.resume(throwing: error)
            }
        }
        guard status == 0 else {
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw TerminalLaunchError(message: text.isEmpty ? "退出码 \(status)" : text)
        }
    }
}
