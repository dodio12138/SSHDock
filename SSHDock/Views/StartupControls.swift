// StartupControls.swift
// SSHDock

import SwiftUI
import ServiceManagement

/// 点一下，再按想要的组合键。esc 取消，⌫ 去掉。
struct HotKeyRecorder: View {
    @ObservedObject private var settings = AppSettings.shared
    @State private var monitor: Any?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                Button(monitor != nil ? "按下组合键…" : settings.hotKey?.label ?? "设置…") { monitor == nil ? start() : stop() }
                    .accessibilityLabel("全局快捷键")
                    .accessibilityValue(settings.hotKey?.label ?? "没有设置")
                if settings.hotKey != nil, monitor == nil {
                    Button("去掉快捷键", systemImage: "xmark") { use(nil) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("去掉快捷键")
                }
            }
            if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(.red) }
        }
        .onDisappear { if monitor != nil { stop() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in if monitor != nil { stop() } }
    }

    private func start() {
        problem = nil
        HotKeyCenter.shared.register(nil)       // 录的时候先放开，才能重按原来那个
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            switch event.keyCode {
            case 53: stop()
            case 51 where event.modifierFlags.isDisjoint(with: [.command, .control, .option]): use(nil)
            default:
                if let key = HotKey(code: event.keyCode, modifiers: event.modifierFlags, characters: event.characters(byApplyingModifiers: [])) {
                    use(key)
                } else {
                    problem = "要带上 ⌃、⌥ 或 ⌘"
                }
            }
            return nil
        }
    }

    private func removeMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func stop() {
        removeMonitor()
        HotKeyCenter.shared.register(settings.hotKey)
    }

    private func use(_ key: HotKey?) {
        removeMonitor()
        problem = nil
        if HotKeyCenter.shared.register(key) {
            settings.hotKey = key
        } else {
            problem = "\(key?.label ?? "") 被别的程序占用了"
            HotKeyCenter.shared.register(settings.hotKey)
        }
    }
}

struct LoginItemToggle: View {
    @State private var isOn = LoginItem.isOn
    @State private var needsApproval = LoginItem.needsApproval
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("登录时启动", isOn: Binding(get: { isOn }, set: change))
            if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(.red) }
            if needsApproval {
                Button("还要在系统设置里允许") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(.link)
            }
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func change(_ on: Bool) {
        do {
            try LoginItem.set(on)
            problem = nil
        } catch { problem = "没能更改：\(error.localizedDescription)" }
        refresh()
    }

    private func refresh() {
        isOn = LoginItem.isOn
        needsApproval = LoginItem.needsApproval
    }
}
