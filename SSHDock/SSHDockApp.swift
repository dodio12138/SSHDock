//
//  SSHDockApp.swift
//  SSHDock
//
//  Created by LevyZhang on 16/04/2026.
//

import SwiftUI
import SwiftData

@main
enum Main {
    static func main() {
        AskPass.runIfRequested()   // 被 ssh 叫来取密码时，到这里就结束
        SSHDockApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppSettings.shared.applyAppearance()
        // 拼音还没选字时，格子里看得见，绑定的值却还是旧的。去点别处或按快捷键之前先把它定下来，
        // 否则「保存」「连接」用的不是眼前看到的内容。
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, event.window === editor.window,
               editor.bounds.contains(editor.convert(event.locationInWindow, from: nil)) { return event }
            Self.commitComposition()
            return event
        }
    }

    static func commitComposition() {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.hasMarkedText() else { return }
        editor.unmarkText()
        editor.didChangeText()
        editor.inputContext?.discardMarkedText()
    }

    /// 关掉主窗口后留在菜单栏
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// 看不见窗口时再重新排序，免得列表在手下移动
    func applicationDidResignActive(_ notification: Notification) { model?.reload() }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model?.hasUnsavedWork == true else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "有修改还没有保存"
        alert.informativeText = "现在退出，这些修改会丢掉。"
        alert.addButton(withTitle: "返回")
        alert.addButton(withTitle: "不保存并退出").hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) { model?.finishPendingDeletes() }
}

struct SSHDockApp: App {
    static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let store: Result<AppModel, Error>

    init() {
        store = Result { AppModel(container: try ConnectionStore.open()) }
        appDelegate.model = try? store.get()
    }

    var body: some Scene {
        Window("SSHDock", id: Self.mainWindowID) {
            switch store {
            case .success(let model): ContentView(model: model).themed()
            case .failure(let error): StoreErrorView(error: error)
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 940, height: 640)
        .windowResizability(.contentMinSize)
        .defaultLaunchBehavior(.presented)   // 上次关着窗口退出，这次也要打开
        .commands { ConnectionCommands(model: try? store.get()) }

        MenuBarExtra("SSHDock", systemImage: "terminal") {
            switch store {
            case .success(let model): MenuBarPanel(model: model).themed()
            case .failure(let error): StoreErrorView(error: error)
            }
        }
        .menuBarExtraStyle(.window)

        Settings { SettingsView() }
    }
}

/// 所有操作在系统菜单里都找得到，也都有快捷键。
struct ConnectionCommands: Commands {
    let model: AppModel?
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建连接") { show { $0.panel = .new } }.keyboardShortcut("n")
            Button("从 ~/.ssh/config 导入…") { show { $0.beginImport() } }.keyboardShortcut("i", modifiers: [.command, .shift])
        }
        CommandMenu("连接") {
            if let model {
                let item = model.selection
                Group {
                    Button("连接") { AppDelegate.commitComposition(); if let item { Task { await model.launch(item) } } }.keyboardShortcut(.return)
                    Button("编辑") { show { $0.toggleEditor() } }.keyboardShortcut("e")
                    Button("复制命令") { if let item { model.copyCommand(item) } }.keyboardShortcut("c", modifiers: [.command, .shift])
                    Button("删除") { if let item { model.delete(item) } }.keyboardShortcut(.delete, modifiers: [.command, .shift])
                }
                .disabled(item == nil)
                Divider()
                ForEach(model.connections.filter { $0.slot > 0 }, id: \.id) { item in
                    Button(item.displayName) { AppDelegate.commitComposition(); Task { await model.launch(item) } }
                        .keyboardShortcut(KeyEquivalent(Character("\(item.slot)")))
                }
            }
        }
    }

    private func show(_ action: (AppModel) -> Void) {
        guard let model else { return }
        openWindow(id: SSHDockApp.mainWindowID)
        action(model)
    }
}
