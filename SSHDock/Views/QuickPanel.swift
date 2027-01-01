// QuickPanel.swift
// SSHDock

import SwiftUI
import AppKit

/// 按全局快捷键弹出的搜索。和菜单栏面板是同一个界面，只是浮在屏幕中间；不切换到 SSHDock，关掉就回到原来的程序。
final class QuickPanel: NSPanel {
    static let size = NSSize(width: 480, height: 384)

    init(model: AppModel) {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .utilityWindow
        title = "SSHDock"
        let view = MenuBarPanel(model: model, quick: self).themed()
            .clipShape(.rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.15)))
            .frame(maxHeight: .infinity, alignment: .top)       // 内容矮的时候，下面是透明的
        contentView = NSHostingView(rootView: view)
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }

    func toggle() { isVisible ? orderOut(nil) : present() }

    func present() {
        let mouse = NSEvent.mouseLocation
        if let area = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? .main)?.visibleFrame {
            setFrameOrigin(NSPoint(x: area.midX - frame.width / 2, y: area.maxY - area.height * 0.2 - frame.height))
        }
        makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { [weak self] in self?.invalidateShadow() }     // 高度可能变了
    }
}
