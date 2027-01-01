// MenuBarPanel.swift
// SSHDock

import SwiftUI

/// 菜单栏面板：和主窗口同一套搜索和次序，每台机器都到得了。
struct MenuBarPanel: View {
    let model: AppModel
    /// 由全局快捷键弹出时，是装着它的窗口
    var quick: QuickPanel?
    @Environment(\.palette) private var palette
    @Environment(\.openSettings) private var openSettings
    @State private var query = ""
    @State private var selectedID: UUID?
    @State private var highlight = RowHighlight()

    var body: some View {
        let items = model.matches(query)
        let current = items.first { $0.id == selectedID } ?? items.first

        VStack(spacing: 0) {
            SearchField(
                text: $query,
                onMove: { step in
                    guard let current, let i = items.firstIndex(of: current) else { return }
                    selectedID = items[min(max(i + step, 0), items.count - 1)].id
                },
                onSubmit: { if let current { connect(current) } else { startNew() } },
                onCancel: { if query.isEmpty { close() } else { query = "" } }
            )
            .padding(.horizontal, 16)
            .frame(height: 52)
            .separator(.bottom)

            if items.isEmpty {
                VStack(spacing: 12) {
                    Text(model.connections.isEmpty ? "还没有连接" : "没有匹配的连接").foregroundStyle(Color(rgb: palette.secondary))
                    Button(query.isEmpty ? "新建连接" : "用它新建", action: startNew).buttonStyle(ActionButtonStyle()).help("↩")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(items, id: \.id) { item in
                                MenuBarRow(model: model, item: item, highlight: highlight, showsAddress: quick != nil) { connect(item) }
                            }
                        }
                        .padding(8)
                        .background(ThinScroller())
                    }
                    .onChange(of: current?.id, initial: true) { _, id in
                        highlight.id = id
                        if let id { proxy.scrollTo(id) }
                    }
                }
            }

            if let notice = model.notice, notice.kind == .error {
                NoticeView(notice: notice, stacked: true, dismiss: model.dismissNotice)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .separator(.top)
            }

            if quick == nil { footer }
        }
        .frame(width: quick == nil ? 360 : QuickPanel.size.width, height: height)
        .background { digitKeys }
        .onChange(of: query) { selectedID = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in query = "" }
    }

    /// 机器少就矮一点。按总数算，打字筛选时不会忽高忽低。
    private var height: CGFloat {
        let limit = quick == nil ? 440 : QuickPanel.size.height
        guard model.notice?.kind != .error else { return limit }
        let chrome: CGFloat = quick == nil ? 52 + 44 : 52
        return min(limit, chrome + 16 + 36 * CGFloat(max(model.connections.count, 3)))
    }

    /// 行上标着 ⌘1，在面板里就要能按，不管有没有被筛掉
    private var digitKeys: some View {
        ForEach(model.connections.filter { $0.slot > 0 }, id: \.id) { item in
            Button("") { connect(item) }.keyboardShortcut(KeyEquivalent(Character("\(item.slot)")))
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func startNew() {
        let text = query        // 关掉面板时会清空
        openMainWindow()
        model.startNew(from: text)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Button("打开 SSHDock") { openMainWindow() }
            Spacer()
            Button("设置") { close(); openSettings(); NSApp.activate(ignoringOtherApps: true) }
            Button("退出") { close(); NSApp.terminate(nil) }
        }
        .buttonStyle(QuietButtonStyle(padding: 8))
        .padding(.horizontal, 8)
        .frame(height: 44)
        .separator(.top)
    }

    private func connect(_ item: ConnectionItem) {
        Task {
            if await model.launch(item), model.notice?.kind != .error { close() } else { quick?.present() }   // 出错要看得见
        }
    }

    private func openMainWindow() {
        close()
        model.openMainWindow()
    }

    /// MenuBarExtra 没有公开的关闭方法。像用户那样再点一次图标，它的开合状态才不会错位。
    private func close() {
        if let quick { return quick.orderOut(nil) }
        guard let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible && $0.className.contains("MenuBarExtra") }) else { return }
        let selector = NSSelectorFromString("statusItem")
        if let bar = NSApp.windows.first(where: { $0.className == "NSStatusBarWindow" }), bar.responds(to: selector),
           let item = bar.value(forKey: "statusItem") as? NSStatusItem, let button = item.button {
            button.performClick(nil)
        } else {
            panel.close()
        }
    }
}

private struct MenuBarRow: View {
    let model: AppModel
    let item: ConnectionItem
    let highlight: RowHighlight
    var showsAddress = false
    let action: () -> Void
    @Environment(\.palette) private var palette
    @State private var hovering = false
    private var isSelected: Bool { highlight.id == item.id }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text(item.displayName).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    if let failure = model.failures[item.id] { FailureMark(failure: failure) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if showsAddress {
                    Text(item.address).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(Color(rgb: palette.secondary))
                        .frame(width: 176, alignment: .leading)
                }
                Group {
                    LastUsed(date: item.lastUsedAt).frame(width: showsAddress ? 68 : nil, alignment: .trailing)
                    Text(item.slot > 0 ? "⌘\(item.slot)" : "").font(.system(size: 12).monospacedDigit())
                        .frame(width: 28, alignment: .trailing)
                }
                .foregroundStyle(Color(rgb: palette.secondary))
            }
            .padding(.horizontal, 8)
            .frame(height: 36)
            .background(Color(rgb: isSelected ? palette.selected : palette.surface).opacity(isSelected || hovering ? 1 : 0),
                        in: .rect(cornerRadius: Metrics.radius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(item.address)
        .accessibilityLabel("连接 \(item.displayName)，\(item.address)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
