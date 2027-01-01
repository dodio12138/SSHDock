//
//  ContentView.swift
//  SSHDock
//

import SwiftUI
import SwiftData

/// 主窗口：搜索、列表，右侧面板按需出现。
struct ContentView: View {
    @Bindable var model: AppModel
    @Environment(\.palette) private var palette
    @State private var isFullScreen = false
    @State private var firstAddress = ""

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    main.frame(maxWidth: .infinity, maxHeight: .infinity)
                    bottomBar
                }
                if showsPanel { ConnectionPanel(model: model).frame(width: 320) }
            }
        }
        .ignoresSafeArea(edges: .top)
        .frame(minWidth: 760, minHeight: 440)
    }

    private var showsPanel: Bool {
        model.panel == .new || model.panel == .importing || (model.panel == .edit && model.selection != nil)
    }

    // MARK: - 顶栏

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(Color(rgb: palette.secondary))
                .accessibilityHidden(true)
            SearchField(
                text: $model.query,
                focusRequests: model.searchRequests,
                onMove: model.moveSelection,
                onSubmit: {
                    if let item = model.selection { Task { await model.launch(item) } }
                    else if model.visible.isEmpty, !model.query.isEmpty { noMatchAction() }
                },
                onCancel: { if !model.query.isEmpty { model.query = "" } else { model.panel = .closed } }
            )
            if !model.query.isEmpty { IconButton("清除搜索", systemImage: "xmark") { model.query = "" } }
            IconButton("新建连接", systemImage: "plus", shortcut: "⌘N") { model.panel = .new }
            IconButton("编辑面板", systemImage: "sidebar.right", shortcut: "⌘E") { model.toggleEditor() }
                .disabled(model.connections.isEmpty)
        }
        .padding(.leading, isFullScreen ? 20 : 96)
        .padding(.trailing, 16)
        .frame(height: Metrics.header)
        .background {
            ZStack {
                Color.clear.contentShape(.rect).gesture(WindowDragGesture())
                WindowChrome(height: Metrics.header, isFullScreen: $isFullScreen) { model.undoManager = $0 }
            }
        }
        .separator(.bottom)
    }

    // MARK: - 中间

    @ViewBuilder
    private var main: some View {
        if model.connections.isEmpty {
            // 面板开着时，要填的都在面板里
            if showsPanel { Color.clear } else { firstRun }
        } else {
            VStack(spacing: 0) {
                if !model.tagCounts.isEmpty { tagBar }
                if model.visible.isEmpty { noMatch } else { ConnectionList(model: model) }
            }
        }
    }

    private var tagBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                tagButton("全部", nil, model.connections.count)
                ForEach(model.tagCounts, id: \.name) { tagButton($0.name, $0.name, $0.count) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .scrollIndicators(.never)
        .frame(height: 44)
    }

    private func tagButton(_ title: String, _ tag: String?, _ count: Int) -> some View {
        Button { model.tag = model.tag == tag ? nil : tag } label: {
            HStack(spacing: 4) {
                Text(title).lineLimit(1)
                Text("\(count)").monospacedDigit().foregroundStyle(Color(rgb: palette.secondary))
            }
        }
        .buttonStyle(QuietButtonStyle(selected: model.tag == tag, padding: 8))
        .accessibilityAddTraits(model.tag == tag ? .isSelected : [])
    }

    private var noMatch: some View {
        VStack(spacing: 16) {
            Text(noMatchText).font(.system(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 8) {
                if model.query.isEmpty {
                    Button("看全部") { model.clearFilters() }.buttonStyle(ActionButtonStyle())
                } else {
                    Button(model.matchesOutsideTag > 0 ? "在全部里看（\(model.matchesOutsideTag)）" : "用它新建", action: noMatchAction)
                        .buttonStyle(ActionButtonStyle()).help("↩")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var noMatchText: String {
        if model.query.isEmpty { return "这个标签下没有连接" }
        return model.matchesOutsideTag > 0 ? "「\(model.tag ?? "")」里没有「\(model.query)」" : "没有匹配「\(model.query)」的连接"
    }

    /// 回车和按钮做同一件事
    private func noMatchAction() {
        if model.matchesOutsideTag > 0 { model.tag = nil } else { model.startNew(from: model.query) }
    }

    private var firstRun: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("连上第一台机器").font(.system(size: 17, weight: .medium)).accessibilityAddTraits(.isHeader)
            HStack(alignment: .bottom, spacing: 8) {
                LineField(label: "地址", text: $firstAddress, prompt: "user@host，或粘贴 ssh 命令", mono: true)
                    .onSubmit(addFirst)
                Button("添加", action: addFirst).buttonStyle(ActionButtonStyle(primary: true))
            }
            HStack(spacing: 8) {
                Button("从 ~/.ssh/config 导入") { model.beginImport() }.buttonStyle(ActionButtonStyle())
                if let backup = model.restorable {
                    Button("恢复 \(backup.day) 的备份（\(backup.archive.connections.count) 条）") { model.restore(backup.archive) }
                        .buttonStyle(ActionButtonStyle())
                }
            }
        }
        .frame(width: 400)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 地址没问题就直接加上；要密码或私钥的，在打开的面板里补
    private func addFirst() {
        model.newDraft.address = firstAddress
        model.newDraft.expandCommand()
        guard model.newDraft.problem == nil else { model.panel = .new; return }
        if model.addNew() {
            firstAddress = ""
            model.panel = .edit
        }
    }

    // MARK: - 底栏

    @ViewBuilder
    private var bottomBar: some View {
        if model.notice != nil || model.selection != nil {
            Group {
                if let notice = model.notice {
                    NoticeView(notice: notice, dismiss: model.dismissNotice).id(notice.id)
                } else if let item = model.selection {
                    HStack(spacing: 8) {
                        Text(model.command(for: item)).font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(rgb: palette.secondary))
                            .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                            .help(model.command(for: item))
                        Spacer(minLength: 8)
                        IconButton("复制命令", systemImage: "doc.on.doc", shortcut: "⇧⌘C") { model.copyCommand(item) }
                    }
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 16)
            .frame(height: 48)
            .separator(.top)
        }
    }
}
