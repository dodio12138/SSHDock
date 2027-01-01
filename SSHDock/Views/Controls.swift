// Controls.swift
// SSHDock
//
// 全部控件的档位：高 28（面板里的输入 30，列表行 40），圆角 6（列表行 8），字号 12 / 13 / 14 / 17。

import SwiftUI
import AppKit

enum Metrics {
    static let header: CGFloat = 60
    static let row: CGFloat = 40
    static let control: CGFloat = 28
    static let radius: CGFloat = 6
    static let rowRadius: CGFloat = 8
}

// MARK: - 按钮

/// 主操作实心，次要操作只有边线。
struct ActionButtonStyle: ButtonStyle {
    var primary = false
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: primary ? .medium : .regular))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(height: Metrics.control)
            .foregroundStyle(Color(rgb: primary ? palette.onAccent : palette.text))
            .background(fill(configuration.isPressed), in: .rect(cornerRadius: Metrics.radius))
            .overlay {
                if !primary { RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Color(rgb: palette.control)) }
            }
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(.rect)
    }

    private func fill(_ pressed: Bool) -> Color {
        primary ? Color(rgb: palette.accent).opacity(pressed ? 0.8 : 1) : pressed ? Color(rgb: palette.selected) : .clear
    }
}

/// 只有图标或文字，移上去才有底色。
struct QuietButtonStyle: ButtonStyle {
    var selected = false
    var padding: CGFloat = 0
    @Environment(\.palette) private var palette
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, padding)
            .frame(minWidth: Metrics.control, minHeight: Metrics.control)
            .foregroundStyle(Color(rgb: selected || hovering ? palette.text : palette.secondary))
            .background(Color(rgb: palette.selected).opacity(configuration.isPressed || selected ? 1 : hovering ? 0.6 : 0),
                        in: .rect(cornerRadius: Metrics.radius))
            .contentShape(.rect)
            .onHover { hovering = $0 }
    }
}

struct IconButton: View {
    let label: String
    let systemImage: String
    var shortcut = ""
    let action: () -> Void

    init(_ label: String, systemImage: String, shortcut: String = "", action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) { Image(systemName: systemImage).font(.system(size: 14)) }
            .buttonStyle(QuietButtonStyle())
            .help(shortcut.isEmpty ? label : "\(label) \(shortcut)")
            .accessibilityLabel(label)
    }
}

// MARK: - 搜索框

/// 用 AppKit 的输入框：上下键和回车经由输入法处理，打中文选字时不会误连。
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    /// 变了就把键盘交给搜索框，并选中已有的字，接着打就是重新搜
    var focusRequests = 0
    var onMove: (Int) -> Void
    var onSubmit: () -> Void
    var onCancel: () -> Void

    @Environment(\.palette) private var palette

    final class Field: NSTextField {
        var onComposing: (String) -> Void = { _ in }

        /// 拼音还没选字时不会发出「文字变了」，在这里把正在拼的字母也交出去，列表才能边打边筛。
        @objc private func selectionChanged(_ notification: Notification) {
            guard let editor = notification.object as? NSTextView, editor === currentEditor(), editor.hasMarkedText() else { return }
            let text = editor.string as NSString, marked = editor.markedRange()
            guard NSMaxRange(marked) <= text.length else { return }
            // 输入法会在音节之间加空格或撇号
            let letters = text.substring(with: marked).filter { $0 != " " && $0 != "'" && $0 != "’" }
            onComposing(text.replacingCharacters(in: marked, with: letters))
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: NSTextView.didChangeSelectionNotification, object: nil)
            NotificationCenter.default.addObserver(
                self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification, object: nil)
            // 打开窗口就能打字
            DispatchQueue.main.async { [weak self] in
                // 已经有别的格子在输入，就不抢
                guard let self, let window = self.window, !(window.firstResponder is NSTextView) else { return }
                window.makeFirstResponder(self)
            }
            // 菜单栏面板会反复打开同一个窗口，每次都要回到搜索框
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
            if let window, window is NSPanel {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(focus), name: NSWindow.didBecomeKeyNotification, object: window)
            }
        }

        @objc private func focus() {
            if currentEditor() == nil { window?.makeFirstResponder(self) }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField
        var handledRequests = 0
        init(_ parent: SearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit()
            case #selector(NSResponder.cancelOperation(_:)): parent.onCancel()
            default: return false
            }
            return true
        }
    }

    /// 当前窗口里，光标是不是在搜索框
    static var hasFocus: Bool { (NSApp.keyWindow?.firstResponder as? NSTextView)?.delegate as AnyObject? is Field }

    func makeCoordinator() -> Coordinator {
        let coordinator = Coordinator(self)
        coordinator.handledRequests = focusRequests
        return coordinator
    }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.onComposing = { [coordinator = context.coordinator] in coordinator.parent.text = $0 }
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 17)
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.setAccessibilityLabel("搜索连接")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.handledRequests != focusRequests {
            context.coordinator.handledRequests = focusRequests
            DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        }
        // 正在拼字时不能碰文字，会打断输入法
        let composing = (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
        if !composing, field.stringValue != text { field.stringValue = text }
        field.textColor = NSColor(Color(rgb: palette.text))
        field.placeholderAttributedString = NSAttributedString(
            string: "搜索", attributes: [.foregroundColor: NSColor(Color(rgb: palette.secondary)), .font: NSFont.systemFont(ofSize: 17)])
    }
}

// MARK: - 表单

/// 标签在上，输入在下，一条底线。
struct LineField<Trailing: View>: View {
    let label: String
    @Binding var text: String
    var prompt = ""
    var mono = false
    var secure = false
    var title = false
    var problem: String?
    @ViewBuilder var trailing: Trailing

    @Environment(\.palette) private var palette
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !title { Text(label).font(.system(size: 12)).foregroundStyle(Color(rgb: palette.secondary)) }
            HStack(spacing: 4) {
                Group {
                    if secure { SecureField(label, text: $text, prompt: Text(verbatim: "")) } else { TextField(label, text: $text, prompt: Text(verbatim: "")) }
                }
                .textFieldStyle(.plain)
                .labelsHidden()
                // 系统的占位文字颜色太淡，改不动，自己画
                .background(alignment: .leading) {
                    if text.isEmpty {
                        Text(prompt).lineLimit(1).foregroundStyle(Color(rgb: palette.secondary)).accessibilityHidden(true)
                    }
                }
                .font(title ? .system(size: 17, weight: .medium) : .system(size: mono ? 12 : 13, design: mono ? .monospaced : .default))
                .focused($focused)
                .accessibilityLabel(label)
                .accessibilityHint(prompt)
                trailing
            }
            .frame(height: title ? 32 : 30)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(Color(rgb: problem != nil ? palette.danger : focused ? palette.accent : palette.control))
                    .frame(height: focused ? 2 : 1)
            }
            if let problem {
                Text(problem).font(.system(size: 12)).foregroundStyle(Color(rgb: palette.danger))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
    }
}

extension LineField where Trailing == EmptyView {
    init(label: String, text: Binding<String>, prompt: String = "", mono: Bool = false, title: Bool = false, problem: String? = nil) {
        self.init(label: label, text: text, prompt: prompt, mono: mono, title: title, problem: problem) { EmptyView() }
    }
}

struct FieldLabel: View {
    let text: String
    @Environment(\.palette) private var palette
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.system(size: 12)).foregroundStyle(Color(rgb: palette.secondary)) }
}

// MARK: - 提示

/// 全 App 只有这一种提示，在窗口底部。
struct NoticeView: View {
    let notice: AppModel.Notice
    /// 窄的地方，按钮放到文字下面
    var stacked = false
    let dismiss: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 8) {
                if notice.kind == .error {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Color(rgb: palette.danger)).accessibilityLabel("出错")
                }
                Text(notice.text).lineLimit(stacked ? 4 : 2).textSelection(.enabled).help(notice.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if !stacked { actions }
                if notice.kind == .error { IconButton("关闭提示", systemImage: "xmark", action: dismiss) }
            }
            if stacked { HStack(spacing: 8) { actions } }
        }
        .accessibilityElement(children: .contain)
        .onAppear { AccessibilityNotification.Announcement(notice.text).post() }
    }

    private var actions: some View {
        ForEach(notice.actions) { action in
            Button(action.title, action: action.run).buttonStyle(ActionButtonStyle())
        }
    }
}

/// 列表里标出上次没连上的。
struct FailureMark: View {
    let failure: ConnectionFailure
    @Environment(\.palette) private var palette
    var body: some View {
        Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(Color(rgb: palette.danger))
            .help("上次没连上：\(failure.reason)").accessibilityLabel("上次没连上")
    }
}

// MARK: - 滚动条

/// 接鼠标时系统默认常驻一条带底槽的粗滚动条，会把右边缘挤歪；改成滚动时才出现的细条。
struct ThinScroller: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            NotificationCenter.default.addObserver(
                self, selector: #selector(apply), name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
            apply()
        }

        @objc private func apply() {
            DispatchQueue.main.async { [weak self] in self?.enclosingScrollView?.scrollerStyle = .overlay }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}
}

extension View {
    func separator(_ edge: Alignment) -> some View { modifier(Separator(edge: edge)) }
}

private struct Separator: ViewModifier {
    let edge: Alignment
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        let vertical = edge == .leading || edge == .trailing
        content.overlay(alignment: edge) {
            Color(rgb: palette.line).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
        }
    }
}
