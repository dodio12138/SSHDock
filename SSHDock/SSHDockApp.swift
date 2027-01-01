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
        FailureReport.runIfRequested()   // 被 connect.sh 叫来说明为什么没连上，说完就结束
        AskPass.runIfRequested()   // 被 ssh 叫来取密码时，到这里就结束
        SSHDockApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?
    private var quickPanel: QuickPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppSettings.shared.applyAppearance()
        HotKeyCenter.shared.action = { [weak self] in self?.toggleQuickPanel() }
        if !HotKeyCenter.shared.register(AppSettings.shared.hotKey), let label = AppSettings.shared.hotKey?.label {
            model?.show(.init(kind: .error, text: "\(label) 被别的程序占用了，可以在设置里换一个"))
        }
        // 随系统登录启动时只待在菜单栏
        if LoginItem.launchedAtLogin {
            DispatchQueue.main.async {
                NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(SSHDockApp.mainWindowID) == true }?.close()
            }
        }
        // 拼音还没选字时，格子里看得见，绑定的值却还是旧的。去点别处或按快捷键之前先把它定下来，
        // 否则「保存」「连接」用的不是眼前看到的内容。
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            if let editor = NSApp.keyWindow?.firstResponder as? NSTextView, event.window === editor.window,
               editor.bounds.contains(editor.convert(event.locationInWindow, from: nil)) { return event }
            Self.commitComposition()
            return event
        }
    }

    private func toggleQuickPanel() {
        guard let model else { return }
        if quickPanel == nil { quickPanel = QuickPanel(model: model) }
        quickPanel?.toggle()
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

    /// 和应用图标同一个图形：三台机器里选中一台。颜色由系统按菜单栏深浅决定。
    private static let menuBarImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            for y in [2.5, 12.5] {
                let bar = NSBezierPath(roundedRect: NSRect(x: 2.5, y: y, width: 13, height: 3), xRadius: 1, yRadius: 1)
                bar.lineWidth = 1
                bar.stroke()
            }
            NSBezierPath(roundedRect: NSRect(x: 2, y: 7, width: 14, height: 4), xRadius: 1.25, yRadius: 1.25).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    init() {
        store = Result { AppModel(
            container: try ConnectionStore.open(),
            backups: AppEnvironment.usesMemoryOnly ? nil : BackupFolder(url: AppEnvironment.backupDirectory)) }
        guard let model = try? store.get() else { return }
        appDelegate.model = model
        if !AppEnvironment.usesMemoryOnly {
            model.watch = FailureReport.watch
            FailureReport.listen { [weak model] in model?.connectionFailed($0, $1) }
        }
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

        MenuBarExtra {
            switch store {
            case .success(let model): MenuBarPanel(model: model).themed()
            case .failure(let error): StoreErrorView(error: error)
            }
        } label: {
            MenuBarIcon(image: Self.menuBarImage, model: try? store.get())
        }
        .menuBarExtraStyle(.window)

        Settings { SettingsView() }
    }
}

/// 菜单栏图标一直都在，由它提供「打开主窗口」，主窗口关着、快速搜索里也能用。
private struct MenuBarIcon: View {
    let image: NSImage
    let model: AppModel?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: image).accessibilityLabel("SSHDock").onAppear {
            model?.openMainWindow = {
                openWindow(id: SSHDockApp.mainWindowID)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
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
        CommandGroup(replacing: .importExport) {
            Button("从备份导入…") { show { $0.importBackup() } }
            Button("导出备份…") { model?.exportBackup() }.disabled(model?.connections.isEmpty != false)
        }
        CommandGroup(after: .pasteboard) {
            Button("搜索") { show { $0.focusSearch() } }.keyboardShortcut("f")
        }
        CommandMenu("连接") {
            if let model {
                let item = model.selection
                Group {
                    Button("连接") { AppDelegate.commitComposition(); if let item { Task { await model.launch(item) } } }.keyboardShortcut(.return)
                    Button("编辑") { show { $0.toggleEditor() } }.keyboardShortcut("e")
                    Button(item.map { $0.slot > 0 } == true ? "取消固定" : "固定") { if let item { model.togglePin(item) } }
                        .keyboardShortcut("p", modifiers: [.command, .shift])
                    Button("创建副本") { if let item { show { $0.duplicate(item) } } }.keyboardShortcut("d")
                    Button("复制命令") { if let item { model.copyCommand(item) } }.keyboardShortcut("c", modifiers: [.command, .shift])
                    Button("删除") { if let item { model.delete(item) } }.keyboardShortcut(.delete, modifiers: [.command, .shift])
                }
                .disabled(item == nil)
                Group {
                    Button("上移") { if let item { model.movePinned(item, by: -1) } }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    Button("下移") { if let item { model.movePinned(item, by: 1) } }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
                }
                .disabled((item?.slot ?? 0) == 0)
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
