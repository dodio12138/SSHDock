// LoginItem.swift
// SSHDock

import AppKit
import ServiceManagement

/// 登录时启动。开关状态以系统为准：用户也能在系统设置里改。
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled || needsApproval }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    /// 只在启动完成的那一刻读得到
    static var launchedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
