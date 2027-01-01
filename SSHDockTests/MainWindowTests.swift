// MainWindowTests.swift
// SSHDockTests
//
// 在屏幕外的真窗口里测界面，不抢前台。设了 SSHDOCK_SNAPSHOT_DIR 就把每个状态存成图。

import Testing
import AppKit
import SwiftUI
import SwiftData
@testable import SSHDock

@MainActor
@Suite(.serialized)
struct MainWindowTests {

    private func sample() -> [ConnectionItem] {
        let now = Date()
        return [
            ConnectionItem(name: "实验室机器人", host: "10.0.0.12", user: "ubuntu", port: 2222, sshKeyPath: "~/.ssh/id_ed25519",
                           tags: ["robot", "lab"], slot: 1, lastUsedAt: now.addingTimeInterval(-7200)),
            ConnectionItem(name: "Orin 感知", host: "10.0.0.31", user: "nvidia", tags: ["robot"], slot: 2, lastUsedAt: now.addingTimeInterval(-90000)),
            ConnectionItem(name: "Web Server", host: "web.example.test", user: "root", tags: ["prod"], slot: 3),
            ConnectionItem(name: "", host: "a-very-long-host-name.with.many.parts.example.test", user: "someone"),
        ] + (1...12).map { ConnectionItem(name: String(format: "node-%02d", $0), host: "10.0.1.\($0)", user: "ubuntu", tags: ["cluster"]) }
    }

    private func makeModel(_ items: [ConnectionItem]) throws -> AppModel {
        let container = try ModelContainer(for: ConnectionItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        items.forEach(container.mainContext.insert)
        try container.mainContext.save()
        let model = AppModel(container: container, passwords: MemoryPasswordStore())
        model.open = { _, _ in }
        return model
    }

    private func show(_ view: some View, size: NSSize, dark: Bool = true) async throws -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: 100), size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentViewController = NSHostingController(rootView: view)
        window.setContentSize(size)
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(500))
        return window
    }

    private func views<T: NSView>(_ type: T.Type, in view: NSView?) -> [T] {
        guard let view else { return [] }
        return ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    private func snapshot(_ window: NSWindow, _ name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["SSHDOCK_SNAPSHOT_DIR"],
              let view = window.contentView?.superview,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: folder).appending(path: "\(name).png"))
    }

    private let size = NSSize(width: 940, height: 640)

    @Test func typeThenReturnConnects() async throws {
        let model = try makeModel(sample())
        var commands: [String] = []
        model.open = { command, _ in commands.append(command) }
        let window = try await show(ContentView(model: model).themed(), size: size)
        defer { window.close() }
        try snapshot(window, "list")

        let field = try #require(views(SearchField.Field.self, in: window.contentView).first)
        let editor = try #require(window.firstResponder as? NSTextView)       // 打开就能打字
        #expect(editor.delegate === field)
        for character in "node" { editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
        #expect(model.query == "node")
        editor.doCommand(by: #selector(NSResponder.moveDown(_:)))
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.selection?.name == "node-02")
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await Task.sleep(for: .milliseconds(200))
        #expect(commands == ["ssh ubuntu@10.0.1.2"])
        editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.query.isEmpty && field.stringValue.isEmpty)
    }

    /// 逐字输入逗号不会被吃掉，保存前不碰真实数据。
    @Test func editingIsADraft() async throws {
        let item = sample()[0]
        let model = try makeModel([item])
        model.panel = .edit
        let window = try await show(ContentView(model: model).themed(), size: size, dark: false)
        defer { window.close() }
        let tags = try #require(views(NSTextField.self, in: window.contentView).first { $0.stringValue == "robot, lab" })
        window.makeFirstResponder(tags)
        let editor = try #require(tags.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        for character in "web, prod" {
            editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(editor.string == "web, prod")
        #expect(item.tags == ["robot", "lab"])
        try await Task.sleep(for: .milliseconds(200))
        try snapshot(window, "edit-dirty")
        #expect(model.save(item) && item.tags == ["web", "prod"])
    }

    @Test func trafficLightsSitOnHeaderCentre() async throws {
        let window = try await show(ContentView(model: try makeModel(sample())).themed(), size: size)
        defer { window.close() }
        window.setContentSize(NSSize(width: 800, height: 500))
        try await Task.sleep(for: .milliseconds(200))
        let button = try #require(window.standardWindowButton(.closeButton))
        let frame = button.convert(button.bounds, to: nil)
        #expect(abs(window.frame.height - frame.midY - Metrics.header / 2) <= 1)
        #expect(frame.minX == 20)
    }

    @Test func everyStateRenders() async throws {
        func capture(_ name: String, dark: Bool = true, size: NSSize? = nil, items: [ConnectionItem]? = nil, _ setup: (AppModel) -> Void) async throws {
            let model = try makeModel(items ?? sample())
            setup(model)
            let window = try await show(ContentView(model: model).themed(), size: size ?? self.size, dark: dark)
            try snapshot(window, name)
            #expect(window.frame.width == (size ?? self.size).width)   // 内容撑不下时窗口会变宽
            window.close()
        }
        let config = FileManager.default.temporaryDirectory.appending(path: "SSHDockTests-\(UUID().uuidString)")
        try "Host robot\n HostName 10.0.0.12\n User ubuntu\nHost gpu\n HostName gpu.lab.test\nHost 10.0.1.9\n".write(to: config, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: config) }

        try await capture("edit", dark: false) { $0.panel = .edit }
        try await capture("new") { $0.panel = .new }
        try await capture("import", dark: false) { $0.configURL = config; $0.beginImport() }
        try await capture("empty", dark: false, items: []) { _ in }
        try await capture("nomatch") { $0.query = "jetson" }
        try await capture("nomatch-tag") { $0.tag = "prod"; $0.query = "node" }
        try await capture("unreachable") { $0.connectionFailed($0.connections[1].id, .unreachable) }
        try await capture("identity", dark: false, size: NSSize(width: 760, height: 440)) {
            $0.connectionFailed($0.connections[0].id, .identityChanged(host: "10.0.0.12", file: nil))
        }
        try await capture("swap", dark: false) { model in
            model.panel = .edit
            var draft = model.draft(for: model.connections[0])
            draft.slot = 2
            model.setDraft(draft, for: model.connections[0])
        }
        try await capture("removed", dark: false) { $0.delete($0.connections[3]) }
        try await capture("failed") {
            $0.show(.init(kind: .error, text: "没能连接「实验室机器人」：macOS 没允许 SSHDock 控制终端",
                          actions: [.init(title: "打开系统设置") {}, .init(title: "复制命令") {}]))
        }
        try await capture("narrow", size: NSSize(width: 760, height: 440)) { $0.panel = .edit }

        let old = AppSettings.shared.themeName
        defer { AppSettings.shared.themeName = old }
        for (index, theme) in Theme.all.enumerated() {
            AppSettings.shared.themeName = theme.name
            try await capture("theme-\(index)", dark: index.isMultiple(of: 2)) { $0.panel = .edit }
        }
    }

    /// 换选中、固定、新增之后，画面上始终只有一行是选中的。
    @Test func onlyOneRowLooksSelected() async throws {
        let model = try makeModel([])
        let window = try await show(ContentView(model: model).themed(), size: size)
        defer { window.close() }
        func selectedRows() throws -> Int {
            let view = try #require(window.contentView?.superview)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsHigh) / view.bounds.height, x = Int(200 * scale)
            let wanted = Theme.all[0].palette(.dark).selected
            var runs = 0, inside = false
            for y in Int(Metrics.header * scale)..<(bitmap.pixelsHigh - Int(50 * scale)) {
                var pixel = [Int](repeating: 0, count: 5)
                bitmap.getPixel(&pixel, atX: x, y: y)       // 原值，不经过色彩转换
                let got = (pixel[0], pixel[1], pixel[2])
                let want = (Int((wanted >> 16) & 255), Int((wanted >> 8) & 255), Int(wanted & 255))
                let hit = abs(got.0 - want.0) < 4 && abs(got.1 - want.1) < 4 && abs(got.2 - want.2) < 4
                if hit, !inside { runs += 1 }
                inside = hit
            }
            return runs
        }
        for host in ["web.test", "two.test", "three.test"] {
            model.newDraft.address = host
            #expect(model.addNew())
            try await Task.sleep(for: .milliseconds(250))
            #expect(try selectedRows() == 1, "加了 \(host)")
            model.togglePin(try #require(model.selection))
            try await Task.sleep(for: .milliseconds(250))
            #expect(try selectedRows() == 1, "固定了 \(host)")
        }
        model.moveSelection(-1)
        try await Task.sleep(for: .milliseconds(250))
        #expect(try selectedRows() == 1)
        try snapshot(window, "one-selected")
    }

    /// 用真的鼠标事件拖动：固定的能换次序，没固定的拖不动，轻点仍然是选中。
    @Test func draggingReordersPinned() async throws {
        let model = try makeModel([])
        let window = try await show(ContentView(model: model).themed(), size: size)
        defer { window.close() }
        for host in ["a.test", "b.test", "c.test"] {     // 在界面开着时加、刚固定完就拖，和真实使用一样
            model.newDraft.address = host
            #expect(model.addNew())
            try await Task.sleep(for: .milliseconds(150))
            model.togglePin(try #require(model.selection))
            try await Task.sleep(for: .milliseconds(150))
        }
        func order() -> [String] { model.connections.map { "\($0.host.prefix { $0 != "." })\($0.slot)" } }
        #expect(order() == ["a1", "b2", "c3"])

        func send(_ type: NSEvent.EventType, _ top: CGFloat) throws {
            let point = NSPoint(x: 120, y: window.contentView!.frame.height - top)
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)))
        }
        func drag(from: CGFloat, to: CGFloat, name: String? = nil) async throws {
            try send(.leftMouseDown, from)
            for step in 1...8 {
                try send(.leftMouseDragged, from + (to - from) * CGFloat(step) / 8)
                try await Task.sleep(for: .milliseconds(20))
            }
            if let name {
                try await Task.sleep(for: .milliseconds(250))
                try snapshot(window, name)
            }
            try send(.leftMouseUp, to)
            try await Task.sleep(for: .milliseconds(200))
        }
        let first = Metrics.header + 16 + 15 + 4 + Metrics.row / 2      // 第一行的中线
        try await drag(from: first + 80, to: first + 8, name: "dragging")
        #expect(order() == ["c1", "a2", "b3"])
        try await drag(from: first, to: first + 500)                    // 拖过头，停在固定的最后一个
        #expect(order() == ["a1", "b2", "c3"])
        try snapshot(window, "dragged")

        model.newDraft.address = "free.test"
        #expect(model.addNew())
        try await Task.sleep(for: .milliseconds(150))

        let free = first + 120 + 16 + 15 + 4
        try await drag(from: free, to: first)
        #expect(order() == ["a1", "b2", "c3", "free0"])
        try send(.leftMouseDown, first + 40)
        try send(.leftMouseUp, first + 40)
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.selection?.host == "b.test")
    }

    /// 三百台机器时，换选中和搜索仍然跟手。
    @Test func longListStaysResponsive() async throws {
        let model = try makeModel((1...300).map { ConnectionItem(name: "node-\($0)", host: "10.0.\($0 / 250).\($0 % 250 + 1)", tags: ["cluster"]) })
        let window = try await show(ContentView(model: model).themed(), size: size)
        defer { window.close() }
        func time(_ change: () -> Void) -> Duration {
            ContinuousClock().measure {
                change()
                RunLoop.main.run(mode: .default, before: Date())
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
            }
        }
        // 取中位数：别的测试同时在跑，偶尔一次会被拖慢
        func median(_ times: [Duration]) -> Duration { times.sorted()[times.count / 2] }
        let move = median((0..<11).map { _ in time { model.moveSelection(1) } })
        var searches: [Duration] = [], clears: [Duration] = []
        for _ in 0..<5 {
            searches.append(time { model.query = "node-2" })
            clears.append(time { model.query = "" })
        }
        let search = median(searches), clear = median(clears)
        print("LONGLIST move \(move) search \(search) clear \(clear)")
        #expect(move < .milliseconds(150) && search < .milliseconds(600) && clear < .milliseconds(600))
    }

    @Test func menuBarAndSettingsRender() async throws {
        let menu = try await show(MenuBarPanel(model: try makeModel(sample())).themed(), size: NSSize(width: 360, height: 440))
        try snapshot(menu, "menubar")
        menu.close()
        let model = try makeModel(sample())
        let quick = QuickPanel(model: model)
        quick.appearance = NSAppearance(named: .darkAqua)
        quick.setFrameOrigin(NSPoint(x: -5000, y: 100))
        quick.orderBack(nil)
        try await Task.sleep(for: .milliseconds(500))
        try snapshot(quick, "quick")
        #expect(quick.frame.size == QuickPanel.size)
        quick.orderOut(nil)
        for (name, items) in [("quick-few", Array(sample().prefix(2))), ("quick-empty", [])] {
            let few = QuickPanel(model: try makeModel(items))
            few.appearance = NSAppearance(named: .darkAqua)
            few.setFrameOrigin(NSPoint(x: -5000, y: 100))
            few.orderBack(nil)
            try await Task.sleep(for: .milliseconds(400))
            try snapshot(few, name)
            few.orderOut(nil)
        }
        let failing = try makeModel(sample())
        failing.show(.init(kind: .error, text: "没能连接「实验室机器人」：macOS 没允许 SSHDock 控制终端",
                           actions: [.init(title: "打开系统设置") {}, .init(title: "复制命令") {}]))
        let failed = try await show(MenuBarPanel(model: failing).themed(), size: NSSize(width: 360, height: 440))
        try snapshot(failed, "menubar-failed")
        failed.close()
        let settings = try await show(SettingsView(), size: NSSize(width: 460, height: 460), dark: false)
        try snapshot(settings, "settings")
        settings.close()
    }
}
