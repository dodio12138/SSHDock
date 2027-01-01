// WindowChrome.swift
// SSHDock

import SwiftUI
import AppKit

/// 顶栏比系统标题栏高，把红黄绿按钮移到顶栏的中线上。全屏时没有这几个按钮。
struct WindowChrome: NSViewRepresentable {
    let height: CGFloat
    @Binding var isFullScreen: Bool
    var onUndoManager: (UndoManager?) -> Void

    final class Probe: NSView {
        var height: CGFloat = 0
        var fullScreenChanged: (Bool) -> Void = { _ in }
        var undoChanged: (UndoManager?) -> Void = { _ in }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            for name in [NSWindow.didResizeNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didEnterFullScreenNotification, NSWindow.didExitFullScreenNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(windowChanged), name: name, object: window)
            }
            undoChanged(window.undoManager)
            windowChanged()
        }

        override func layout() {
            super.layout()
            alignButtons()
        }

        @objc private func windowChanged() {
            guard let window else { return }
            fullScreenChanged(window.styleMask.contains(.fullScreen))
            alignButtons()
        }

        private func alignButtons() {
            guard let window, !window.styleMask.contains(.fullScreen),
                  let close = window.standardWindowButton(.closeButton),
                  let titlebar = close.superview, let container = titlebar.superview else { return }
            let frame = NSRect(x: 0, y: window.frame.height - height, width: window.frame.width, height: height)
            if container.frame != frame { container.frame = frame }
            for (index, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() {
                guard let button = window.standardWindowButton(kind) else { continue }
                let origin = NSPoint(x: 20 + CGFloat(index) * 20, y: (titlebar.bounds.height - button.frame.height) / 2)
                if button.frame.origin != origin { button.setFrameOrigin(origin) }
            }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.height = height
        view.fullScreenChanged = { value in
            DispatchQueue.main.async { if isFullScreen != value { isFullScreen = value } }
        }
        view.undoChanged = onUndoManager
        return view
    }

    func updateNSView(_ view: Probe, context: Context) {}
}
