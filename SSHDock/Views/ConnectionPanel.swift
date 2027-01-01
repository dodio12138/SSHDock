// ConnectionPanel.swift
// SSHDock

import SwiftUI
import AppKit

/// 右侧面板：编辑、新建、导入共用一个位置。
struct ConnectionPanel: View {
    @Bindable var model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            if model.panel == .importing {
                ImportForm(model: model)
            } else if model.panel == .new {
                DraftForm(
                    draft: $model.newDraft, hasSecret: false, slots: slotOwners(except: nil), isNew: true,
                    importAction: { model.beginImport() }, submit: { model.addNew() }
                ) { showProblem in
                    Spacer()
                    Button("取消") { model.panel = .closed }.buttonStyle(ActionButtonStyle())
                    Button("添加") { if !showProblem() { model.addNew() } }.buttonStyle(ActionButtonStyle(primary: true))
                }
            } else if let item = model.selection {
                DraftForm(
                    draft: Binding(get: { model.draft(for: item) }, set: { model.setDraft($0, for: item) }),
                    hasSecret: model.passwords.contains(item.id),
                    readSecret: { try model.passwords.password(for: item.id) },
                    slots: slotOwners(except: item.id), savedSlot: item.slot, focusField: $model.focusField, isNew: false, submit: { model.save(item) }
                ) { showProblem in
                    if model.drafts[item.id] == nil {
                        Button("删除连接") { model.delete(item) }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color(rgb: palette.danger))
                            .frame(height: Metrics.control)
                            .contentShape(.rect)
                        Spacer()
                    } else {
                        Spacer()
                        Button("还原") { model.revert(item) }.buttonStyle(ActionButtonStyle())
                        Button("保存") { if !showProblem() { model.save(item) } }.buttonStyle(ActionButtonStyle(primary: true))
                    }
                }
                .id(item.id)
            }
        }
        .frame(maxHeight: .infinity)
        .background(Color(rgb: palette.surface))
        .separator(.leading)
        .onExitCommand { model.panel = .closed }
    }

    private func slotOwners(except id: UUID?) -> [Int: String] {
        Dictionary(model.connections.filter { $0.slot > 0 && $0.id != id }.map { ($0.slot, $0.displayName) }, uniquingKeysWith: { a, _ in a })
    }
}

private struct PanelFooter<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 8) { content }
            .padding(.horizontal, 20)
            .frame(height: 48)
            .separator(.top)
    }
}

// MARK: - 编辑和新建

private struct DraftForm<Footer: View>: View {
    @Binding var draft: ConnectionDraft
    let hasSecret: Bool
    var readSecret: () throws -> String? = { nil }
    let slots: [Int: String]
    /// 现在占着的数字；换到别人的数字时，这个给对方
    var savedSlot = 0
    var focusField: Binding<AppModel.Field?> = .constant(nil)
    let isNew: Bool
    var importAction: (() -> Void)?
    let submit: () -> Void
    /// 参数返回 true 表示有问题并已显示出来
    @ViewBuilder let footer: (_ showProblem: @escaping () -> Bool) -> Footer

    @Environment(\.palette) private var palette
    @State private var problem: String?
    @State private var revealed = false
    @State private var saved: String?

    private enum Focus { case address, secret }
    @FocusState private var focus: Focus?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LineField(label: "名称", text: $draft.name, prompt: namePrompt, title: true)
                    LineField(label: "地址", text: $draft.address, prompt: "user@host，或粘贴 ssh 命令", mono: true, problem: problem)
                        .focused($focus, equals: .address)
                    auth
                    LineField(label: "标签", text: $draft.tags, prompt: "robot, lab")
                    slotPicker
                    LineField(label: "额外参数", text: $draft.options, prompt: "-o ServerAliveInterval=30", mono: true)
                    if let importAction {
                        Button("从 ~/.ssh/config 导入", action: importAction).buttonStyle(ActionButtonStyle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .background(ThinScroller())
            }
            PanelFooter { footer(showProblem) }
        }
        .onSubmit { if !showProblem() { submit() } }
        .task { if isNew { await hold(.address) } }
        .task(id: focusField.wrappedValue) {
            guard let field = focusField.wrappedValue else { return }
            await hold(field == .address ? .address : .secret)
            if !Task.isCancelled { focusField.wrappedValue = nil }
        }
        .onChange(of: draft.address) { old, new in
            problem = nil
            // 一次多出好几个字是粘贴；手打的等离开这一格再整理
            if new.count - old.count > 4 { draft.expandCommand() }
        }
        .onChange(of: draft) { problem = nil }
        .onChange(of: draft.secret) { old, new in
            if new.isEmpty, old.count > 1 { hideSecret() }      // 刚保存或还原
        }
        .onChange(of: focus) { old, _ in
            guard old == .address, !draft.address.isEmpty else { return }
            draft.expandCommand()
            _ = showProblem()
        }
    }

    /// 窗口刚打开或刚切到前面时，系统会把光标放回搜索框。头半秒看着，被拿走了才要回来；
    /// 没被拿走就别碰：重新聚焦会选中已经打的字，接着打就把它盖掉了。
    private func hold(_ field: Focus) async {
        focus = field
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
            if SearchField.hasFocus {
                focus = nil
                focus = field
            }
        }
    }

    private func showProblem() -> Bool {
        problem = draft.problem
        return problem != nil
    }

    private var namePrompt: String {
        (try? SSHAddress(parsing: draft.address))?.host ?? (isNew ? "新连接" : "名称")
    }

    // MARK: 登录方式

    private var auth: some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel("登录方式")
            HStack(spacing: 2) {
                ForEach(ConnectionDraft.Auth.allCases) { kind in
                    let on = draft.auth == kind
                    Button { draft.auth = kind; draft.secret = ""; hideSecret() } label: {
                        Text(kind.rawValue).fontWeight(on ? .medium : .regular)
                            .frame(maxWidth: .infinity).frame(height: 26)
                            .background(Color(rgb: palette.selected).opacity(on ? 1 : 0), in: .rect(cornerRadius: 4))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Color(rgb: palette.control)))

            switch draft.auth {
            case .standard: EmptyView()
            case .password: secretField("密码", prompt: "存进钥匙串")
            case .key:
                LineField(label: "私钥文件", text: $draft.keyPath, prompt: "~/.ssh/id_ed25519", mono: true) {
                    IconButton("选择私钥文件", systemImage: "folder", action: pickKey)
                }
                secretField("口令", prompt: "没有就不填")
            }
        }
    }

    /// 已经存着、并且没换登录方式，才提示「已保存」
    private func secretField(_ label: String, prompt: String) -> some View {
        LineField(label: label, text: saved == nil ? $draft.secret : .constant(saved ?? ""),
                  prompt: hasSecret ? "已保存，输入新的可替换" : prompt, secure: !revealed) {
            IconButton(revealed ? "隐藏\(label)" : "显示\(label)", systemImage: revealed ? "eye.slash" : "eye", action: toggleSecret)
        }
        .focused($focus, equals: .secret)
    }

    private func toggleSecret() {
        if revealed { return hideSecret() }
        // 没在输入新的，就看已经保存的那个；这时才读钥匙串
        if draft.secret.isEmpty, hasSecret {
            do { saved = try readSecret() } catch { problem = error.localizedDescription; return }
        }
        revealed = true
    }

    private func hideSecret() {
        revealed = false
        saved = nil
    }

    private func pickKey() {
        let panel = NSOpenPanel()
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".ssh")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        draft.keyPath = (url.path as NSString).abbreviatingWithTildeInPath
    }

    // MARK: 快捷键

    private var slotPicker: some View {
        VStack(alignment: .leading, spacing: 4) {
            FieldLabel("固定到快捷键")
            HStack(spacing: 2) {
                ForEach(1..<10) { n in
                    let on = draft.slot == n
                    let owner = slots[n]
                    Button { draft.slot = on ? 0 : n } label: {
                        Text("⌘\(n)").font(.system(size: 12)).monospacedDigit()
                            .foregroundStyle(Color(rgb: owner == nil || on ? palette.text : palette.secondary))
                            .frame(maxWidth: .infinity).frame(height: Metrics.control)
                            .background(Color(rgb: palette.selected).opacity(on ? 1 : 0), in: .rect(cornerRadius: Metrics.radius))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(owner.map { "⌘\(n)，现在是「\($0)」" } ?? "⌘\(n)")
                    .accessibilityLabel(owner.map { "⌘\(n)，现在是 \($0)" } ?? "⌘\(n)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if let owner = slots[draft.slot] {
                Text(savedSlot > 0 ? "保存后和「\(owner)」对调" : "保存后「\(owner)」不再固定")
                    .font(.system(size: 12)).foregroundStyle(Color(rgb: palette.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - 导入

private struct ImportForm: View {
    @Bindable var model: AppModel
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text("从 ~/.ssh/config 导入").font(.system(size: 17, weight: .medium))
                        .padding(.bottom, 12)
                        .accessibilityAddTraits(.isHeader)
                    if let error = model.importError {
                        Text(error).foregroundStyle(Color(rgb: palette.secondary)).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(model.importHosts) { host in row(host) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(ThinScroller())
            }
            PanelFooter {
                Spacer()
                Button("取消") { model.panel = .closed }.buttonStyle(ActionButtonStyle())
                if model.importError == nil {
                    Button("导入 \(model.importSelection.count) 条") { model.importSelected() }
                        .buttonStyle(ActionButtonStyle(primary: true))
                        .disabled(model.importSelection.isEmpty)
                }
            }
        }
    }

    private func row(_ host: SSHConfigHost) -> some View {
        let done = model.isImported(host)
        return Toggle(isOn: Binding(
            get: { done || model.importSelection.contains(host.alias) },
            set: { if $0 { model.importSelection.insert(host.alias) } else { model.importSelection.remove(host.alias) } }
        )) {
            VStack(alignment: .leading, spacing: 0) {
                Text(host.alias).fontWeight(.medium).lineLimit(1)
                Text(done ? "已经在列表里" : host.address).font(.system(size: 12, design: done ? .default : .monospaced))
                    .foregroundStyle(Color(rgb: palette.secondary)).lineLimit(1).truncationMode(.middle)
                    .help(host.address)
            }
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, minHeight: Metrics.row, alignment: .leading)
            .contentShape(.rect)
        }
        .toggleStyle(.checkbox)
        .disabled(done)
    }
}
