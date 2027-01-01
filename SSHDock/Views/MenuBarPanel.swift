// MenuBarPanel.swift
// SSHDock

import SwiftUI

/// 菜单栏面板：和主窗口同一套搜索和次序，每台机器都到得了。
struct MenuBarPanel: View {
    let model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var query = ""
    @State private var selectedID: UUID?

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
                onSubmit: { if let current { connect(current) } },
                onCancel: { if query.isEmpty { close() } else { query = "" } }
            )
            .padding(.horizontal, 16)
            .frame(height: 52)
            .separator(.bottom)

            if items.isEmpty {
                Text(model.connections.isEmpty ? "还没有连接" : "没有匹配的连接")
                    .foregroundStyle(Color(rgb: palette.secondary))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(items, id: \.id) { item in
                                MenuBarRow(item: item, isSelected: item.id == current?.id) { connect(item) }.id(item.id)
                            }
                        }
                        .padding(8)
                        .background(ThinScroller())
                    }
                    .onChange(of: current?.id) { _, id in if let id { proxy.scrollTo(id) } }
                }
            }

            if let notice = model.notice, notice.kind == .error {
                NoticeView(notice: notice, stacked: true, dismiss: model.dismissNotice)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .separator(.top)
            }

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
        .frame(width: 360, height: 440)
        .onChange(of: query) { selectedID = nil }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in query = "" }
    }

    private func connect(_ item: ConnectionItem) {
        Task { if await model.launch(item), model.notice?.kind != .error { close() } }
    }

    private func openMainWindow() {
        close()
        openWindow(id: SSHDockApp.mainWindowID)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// MenuBarExtra 没有公开的关闭方法。像用户那样再点一次图标，它的开合状态才不会错位。
    private func close() {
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
    let item: ConnectionItem
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(item.displayName).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                    LastUsed(date: item.lastUsedAt)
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
