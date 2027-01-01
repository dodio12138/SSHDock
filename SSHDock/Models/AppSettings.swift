// AppSettings.swift
// SSHDock
//
// 轻量首选项，使用 UserDefaults 持久化。

import AppKit
import Combine

final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    // 首选终端
    @Published var preferredTerminal: PreferredTerminal {
        didSet { AppEnvironment.defaults.set(preferredTerminal.rawValue, forKey: Keys.preferredTerminal) }
    }

    // 自定义终端应用名称（当 preferredTerminal == .custom 时使用）
    @Published var customTerminalApp: String {
        didSet { AppEnvironment.defaults.set(customTerminalApp, forKey: Keys.customTerminalApp) }
    }

    @Published var themeName: String {
        didSet { AppEnvironment.defaults.set(themeName, forKey: Keys.themeName) }
    }

    @Published var appearance: Appearance {
        didSet {
            AppEnvironment.defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    /// 设在整个 App 上，菜单栏面板和设置窗口才会一起变
    func applyAppearance() {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private init() {
        let raw = AppEnvironment.defaults.string(forKey: Keys.preferredTerminal) ?? ""
        preferredTerminal = PreferredTerminal(rawValue: raw) ?? .terminal
        customTerminalApp = AppEnvironment.defaults.string(forKey: Keys.customTerminalApp) ?? ""
        themeName = AppEnvironment.defaults.string(forKey: Keys.themeName) ?? Theme.all[0].name
        appearance = AppEnvironment.defaults.string(forKey: Keys.appearance).flatMap(Appearance.init) ?? .system
    }

    private enum Keys {
        static let preferredTerminal = "preferredTerminal"
        static let customTerminalApp = "customTerminalApp"
        static let themeName         = "themeName"
        static let appearance        = "appearance"
    }
}
