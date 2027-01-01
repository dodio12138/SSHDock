// AppEnvironment.swift
// SSHDock
//
// 数据放在哪里。测试和手动试用可以用环境变量隔离，绝不碰真实数据。

import Foundation

nonisolated enum AppEnvironment {
    static let bundleID = "levyflight.SSHDock"
    static let dataDirectoryKey = "SSHDOCK_DATA_DIR"
    static let inMemoryKey = "SSHDOCK_IN_MEMORY"

    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    /// 单元测试会启动整个 App，所以在测试里一律只用内存。
    static var usesMemoryOnly: Bool {
        env[inMemoryKey] == "1" || env["XCTestConfigurationFilePath"] != nil
    }

    /// 指定了独立数据目录（手动试用）。
    static var customDataDirectory: String? {
        env[dataDirectoryKey].flatMap { $0.isEmpty ? nil : $0 }
    }

    static var isIsolated: Bool { usesMemoryOnly || customDataDirectory != nil }

    static var dataDirectory: URL {
        if let customDataDirectory {
            return URL(fileURLWithPath: customDataDirectory, isDirectory: true)
        }
        return URL.applicationSupportDirectory.appending(path: "SSHDock", directoryHint: .isDirectory)
    }

    static var backupDirectory: URL { dataDirectory.appending(path: "Backups", directoryHint: .isDirectory) }

    static var keychainService: String {
        isIsolated ? "\(bundleID).isolated" : "\(bundleID).connection"
    }

    static let defaults: UserDefaults =
        isIsolated ? (UserDefaults(suiteName: "\(bundleID).isolated") ?? .standard) : .standard
}
