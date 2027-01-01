// FlowTests.swift
// SSHDockTests
//
// 主线旁边的小路：关掉面板接着打字、快速搜索里的数字键、固定、标签里搜不到。

import Testing
import AppKit
import SwiftUI
import SwiftData
@testable import SSHDock

/// 放在 MainWindowTests 里面，和它依次跑：两个窗口同时打字会抢同一个系统输入框。
extension MainWindowTests {
@MainActor
@Suite(.serialized)
struct FlowTests {

    private func makeModel(_ items: [ConnectionItem]) throws -> AppModel {
        let container = try ModelContainer(for: ConnectionItem.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        items.forEach(container.mainContext.insert)
        try container.mainContext.save()
        let model = AppModel(container: container, passwords: MemoryPasswordStore())
        model.open = { _, _ in }
        return model
    }

    private func find<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        guard let view else { return nil }
        return view as? T ?? view.subviews.lazy.compactMap { find(type, in: $0) }.first
    }

    /// 改完一条，关掉面板，接着打字就是搜索。
    @Test func closingPanelReturnsToSearch() async throws {
        let model = try makeModel([ConnectionItem(name: "a", host: "a.test")])
        model.panel = .edit
        let window = NSWindow(contentRect: NSRect(x: -5000, y: 100, width: 940, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: ContentView(model: model).themed())
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(500))
        let search = try #require(find(SearchField.Field.self, in: window.contentView))
        window.makeFirstResponder(nil)
        #expect(search.currentEditor() == nil)
        model.panel = .closed
        try await Task.sleep(for: .milliseconds(300))
        #expect(search.currentEditor() != nil)
    }

    /// 面板里标着 ⌘1，就要能按，而且连完要关掉。
    @Test func digitConnectsFromQuickPanel() async throws {
        let model = try makeModel([ConnectionItem(name: "a", host: "a.test", slot: 1), ConnectionItem(name: "b", host: "b.test")])
        var commands: [String] = []
        model.open = { command, _ in commands.append(command) }
        let panel = QuickPanel(model: model)
        panel.orderBack(nil)
        defer { panel.close() }
        try await Task.sleep(for: .milliseconds(500))
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
            windowNumber: panel.windowNumber, context: nil, characters: "1", charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18))
        #expect(panel.performKeyEquivalent(with: event))
        try await Task.sleep(for: .milliseconds(400))
        #expect(commands == ["ssh a.test"])
        #expect(!panel.isVisible)
    }

    @Test func pinTakesFirstFreeDigit() throws {
        let a = ConnectionItem(name: "a", host: "a.test", slot: 1), b = ConnectionItem(name: "b", host: "b.test", slot: 3)
        let c = ConnectionItem(name: "c", host: "c.test")
        let model = try makeModel([a, b, c])
        var draft = model.draft(for: c)
        draft.name = "c2"
        model.setDraft(draft, for: c)
        model.togglePin(c)
        #expect(c.slot == 2 && model.selection === c)
        #expect(model.drafts[c.id]?.name == "c2" && model.drafts[c.id]?.slot == 2)     // 没保存的修改还在，也不会改回去
        model.togglePin(c)
        #expect(c.slot == 0)

        let full = try makeModel((1...9).map { ConnectionItem(name: "\($0)", host: "h\($0).test", slot: $0) } + [ConnectionItem(name: "x", host: "x.test")])
        let extra = try #require(full.connections.last)
        full.togglePin(extra)
        #expect(extra.slot == 0 && full.notice != nil && Set(full.connections.map(\.slot)).count == 10)
    }

    @Test func searchInsideTagPointsOutside() throws {
        let model = try makeModel([ConnectionItem(name: "a", host: "a.test", tags: ["x"]), ConnectionItem(name: "b", host: "b.test")])
        model.tag = "x"
        model.query = "b.test"
        #expect(model.visible.isEmpty && model.matchesOutsideTag == 1)
        model.tag = nil
        #expect(model.visible.count == 1 && model.matchesOutsideTag == 0)
    }

    @Test func newFromSearchText() throws {
        let model = try makeModel([])
        model.startNew(from: "pi@10.0.0.9")
        #expect(model.panel == .new && model.newDraft.address == "pi@10.0.0.9" && model.newDraft.name.isEmpty)
        model.newDraft = ConnectionDraft()
        model.startNew(from: "实验室 机器人")
        #expect(model.newDraft.name == "实验室 机器人" && model.newDraft.address.isEmpty)
    }

    /// 一打开窗口就按 ⌘N，光标也要留在地址，不能被搜索框抢走。
    @Test(arguments: [0, 30, 120, 500]) func newKeepsFocusInAddress(delay: Int) async throws {
        let model = try makeModel([])
        let window = NSWindow(contentRect: NSRect(x: -5000, y: 100, width: 940, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: ContentView(model: model).themed())
        window.orderBack(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(delay))
        model.panel = .new
        try await Task.sleep(for: .milliseconds(700))
        let search = try #require(find(SearchField.Field.self, in: window.contentView))
        #expect(search.currentEditor() == nil, "先：搜索框占着")
        let editor = try #require(window.firstResponder as? NSTextView)
        editor.insertText("o", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(300))
        #expect(search.currentEditor() == nil && model.newDraft.address == "o", "后：\(model.newDraft.address)")
    }
}
}
