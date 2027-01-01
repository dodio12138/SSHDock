// AppModel.swift
// SSHDock
//
// 主窗口、菜单栏面板和菜单命令共用的状态。所有改动都从这里走：存不上就退回原值并说明原因。

import AppKit
import SwiftData
import UniformTypeIdentifiers

@Observable
final class AppModel {

    enum Panel: Equatable { case closed, edit, new, importing }

    struct Notice: Identifiable {
        enum Kind { case info, error }
        struct Action: Identifiable {
            let title: String
            let run: @MainActor () -> Void
            var id: String { title }
        }
        let id = UUID()
        var kind = Kind.info
        let text: String
        var actions: [Action] = []
    }

    private(set) var connections: [ConnectionItem] = []
    private(set) var notice: Notice?
    private(set) var launching: Set<UUID> = []
    /// 每条连接没保存的修改。换一条再回来还在。
    private(set) var drafts: [UUID: ConnectionDraft] = [:]
    /// 上次没连上的，和原因。再连一次或改过之后就清掉。
    private(set) var failures: [UUID: ConnectionFailure] = [:]
    enum Field { case address, secret }
    /// 打开面板后，光标要放进的那一格
    var focusField: Field?
    /// 新建填了一半也留着
    var newDraft = ConnectionDraft()
    var panel = Panel.closed { didSet { if panel == .closed, oldValue != .closed { focusSearch() } } }
    /// 每加一次，主窗口的搜索框就接管键盘
    private(set) var searchRequests = 0
    var selectedID: UUID?
    var query = "" { didSet { if query != oldValue { selectedID = nil } } }
    var tag: String? { didSet { if tag != oldValue { selectedID = nil } } }

    private(set) var importHosts: [SSHConfigHost] = []
    private(set) var importError: String?
    var importSelection: Set<String> = []

    /// 主窗口出现后由界面填上，⌘Z 才能撤销删除
    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored let passwords: any PasswordStoring
    @ObservationIgnored var configURL = SSHConfig.defaultURL
    /// 交给终端之前再包一层，用来知道连没连上
    @ObservationIgnored var watch: (String, UUID) -> String = { command, _ in command }
    /// 界面出现后填上；从菜单栏面板也能打开主窗口
    @ObservationIgnored var openMainWindow: () -> Void = {}
    @ObservationIgnored var open: (String, PreferredTerminal) async throws -> Void = { command, terminal in
        try await TerminalLauncher.launch(
            command: command, preferred: terminal, customAppName: AppSettings.shared.customTerminalApp,
            iTermTab: AppSettings.shared.opensITermTab)
    }

    /// 列表空着、却有备份时，可以恢复的那一份
    private(set) var restorable: (day: String, archive: ConnectionArchive)?

    private let container: ModelContainer
    private let backups: BackupFolder?
    private var context: ModelContext { container.mainContext }
    @ObservationIgnored private var noticeTimer: Task<Void, Never>?
    /// 删掉但还能撤销的连接；提示消失后才删它们的密码
    @ObservationIgnored private var pendingSecrets: [UUID] = []

    init(container: ModelContainer, passwords: any PasswordStoring = PasswordStore.shared, backups: BackupFolder? = nil) {
        self.container = container
        self.passwords = passwords
        self.backups = backups
        reload()
        backUp()
    }

    // MARK: - 列表

    /// 重新读取并排序。连接之后不马上调用，免得列表在手下移动。
    func reload() {
        do {
            connections = try context.fetch(FetchDescriptor<ConnectionItem>()).sorted { Self.comesFirst($0, $1) }
            restorable = connections.isEmpty ? backups?.latest : nil
        } catch {
            show(Notice(kind: .error, text: "读不出连接：\(error.localizedDescription)"))
        }
    }

    private static func comesFirst(_ a: ConnectionItem, _ b: ConnectionItem) -> Bool {
        if (a.slot > 0) != (b.slot > 0) { return a.slot > 0 }
        if a.slot != b.slot { return a.slot < b.slot }
        if a.lastUsedAt != b.lastUsedAt { return (a.lastUsedAt ?? .distantPast) > (b.lastUsedAt ?? .distantPast) }
        return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
    }

    func matches(_ query: String, tag: String? = nil) -> [ConnectionItem] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return connections.filter { item in
            if let tag, !item.tags.contains(tag) { return false }
            let text = [item.name, Self.pinyin(item.name), item.address, item.sshAddress.text, item.tags.joined(separator: " ")].joined(separator: " ")
            return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
        }
    }

    /// 「机器人」→「jiqiren」，开着拼音不选字也能搜到
    private static func pinyin(_ name: String) -> String {
        guard name.contains(where: { !$0.isASCII }) else { return "" }
        return (name.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? "")
            .filter { !$0.isWhitespace }
    }

    var visible: [ConnectionItem] { matches(query, tag: tag) }

    /// 没有选过，或选中的被筛掉了，就是第一条
    func current(in items: [ConnectionItem]) -> ConnectionItem? {
        items.first { $0.id == selectedID } ?? items.first
    }

    var selection: ConnectionItem? { panel == .new || panel == .importing ? nil : current(in: visible) }

    var tagCounts: [(name: String, count: Int)] {
        Dictionary(connections.flatMap(\.tags).map { ($0, 1) }, uniquingKeysWith: +)
            .map { (name: $0.key, count: $0.value) }
            .sorted { ($1.count, $0.name) < ($0.count, $1.name) }
    }

    func moveSelection(_ step: Int) {
        let items = visible
        guard let current = current(in: items), let index = items.firstIndex(of: current) else { return }
        selectedID = items[min(max(index + step, 0), items.count - 1)].id
        leaveSideTask()
    }

    func select(_ item: ConnectionItem) {
        selectedID = item.id
        leaveSideTask()
        if failures[item.id] != nil, pendingSecrets.isEmpty { explainFailure(item) }
    }

    private func leaveSideTask() {
        if panel == .new || panel == .importing { panel = .edit }
    }

    func toggleEditor() { panel = panel == .edit ? .closed : .edit }

    func focusSearch() { searchRequests += 1 }

    /// 搜不到的，就用打的字新建：像地址就当地址，不像就当名称。
    func startNew(from text: String = "") {
        if !text.isEmpty {
            var draft = ConnectionDraft()
            draft.address = text
            if draft.problem == nil { newDraft.address = text } else { newDraft.name = text }
        }
        panel = .new
    }

    /// 选着标签没搜到，但别处有
    var matchesOutsideTag: Int { tag == nil || query.isEmpty ? 0 : matches(query).count }

    func clearFilters() {
        query = ""
        tag = nil
    }

    // MARK: - 连接

    @discardableResult
    func launch(_ item: ConnectionItem, in terminal: PreferredTerminal? = nil) async -> Bool {
        // 双击之后再点一下，不会开两个窗口
        guard !launching.contains(item.id) else { return false }
        // 面板里改了还没保存：画面显示新值，就用新值连
        if drafts[item.id] != nil, !save(item) { return false }

        launching.insert(item.id)
        defer { launching.remove(item.id) }
        failures[item.id] = nil
        let terminal = terminal ?? AppSettings.shared.preferredTerminal
        do {
            let hasPassword = passwords.contains(item.id)
            let host = hasPassword
                ? await SSHCommandGenerator.actualHost(sshArguments: try SSHCommandGenerator.generateSSHArguments(for: item))
                : nil
            let command = try SSHCommandGenerator.generateLaunchCommand(
                for: item, hasPassword: hasPassword, promptHost: host)
            try await open(watch(command, item.id), terminal)
            if notice?.kind == .error { dismissNotice() }
            item.lastUsedAt = Date()
            do { try saveContext() } catch {
                show(Notice(kind: .error, text: "已经打开终端，但没能记下使用时间：\(error.localizedDescription)"))
            }
            return true
        } catch {
            var actions: [Notice.Action] = []
            if (error as? TerminalLaunchError)?.needsPermission == true {
                actions.append(.init(title: "打开系统设置") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                })
            } else if terminal != .terminal {
                actions.append(.init(title: "改用 Terminal") { [weak self] in
                    Task { await self?.launch(item, in: .terminal) }
                })
            }
            actions.append(.init(title: "复制命令") { [weak self] in self?.copyCommand(item) })
            show(Notice(kind: .error, text: "没能连接「\(item.displayName)」：\(error.localizedDescription)", actions: actions))
            return false
        }
    }

    /// ssh 在终端里没连上。
    func connectionFailed(_ id: UUID, _ failure: ConnectionFailure) {
        guard let item = connections.first(where: { $0.id == id }) else { return }
        failures[id] = failure
        // 刚删了东西、还能撤销时，不抢那条提示；列表里的标记还在
        if pendingSecrets.isEmpty { explainFailure(item) }
    }

    private func explainFailure(_ item: ConnectionItem) {
        guard let failure = failures[item.id] else { return }
        let actions = failure.steps.map { step -> Notice.Action in
            switch step {
            case .editLogin: .init(title: "改登录方式") { [weak self] in self?.fix(item, .secret) }
            case .editAddress: .init(title: "改地址") { [weak self] in self?.fix(item, .address) }
            case .retry: .init(title: "再试一次") { [weak self] in Task { await self?.launch(item) } }
            case .copy(let title, let command): .init(title: title) { [weak self] in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                self?.show(Notice(text: "已复制，在终端里粘贴运行"))
            }
            }
        }
        show(Notice(kind: .error, text: "没能连接「\(item.displayName)」：\(failure.reason)", actions: actions))
    }

    private func fix(_ item: ConnectionItem, _ field: Field) {
        dismissNotice()
        openMainWindow()
        if !visible.contains(item) { clearFilters() }
        selectedID = item.id
        panel = .edit
        focusField = field
    }

    func command(for item: ConnectionItem) -> String {
        (try? SSHCommandGenerator.generateSSHCommand(for: item)) ?? ""
    }

    func copyCommand(_ item: ConnectionItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command(for: item), forType: .string)
        show(Notice(text: "已复制命令"))
    }

    // MARK: - 编辑

    func draft(for item: ConnectionItem) -> ConnectionDraft {
        drafts[item.id] ?? ConnectionDraft(item, hasSecret: passwords.contains(item.id))
    }

    func setDraft(_ draft: ConnectionDraft, for item: ConnectionItem) {
        let original = ConnectionDraft(item, hasSecret: passwords.contains(item.id))
        drafts[item.id] = draft == original ? nil : draft
    }

    func revert(_ item: ConnectionItem) { drafts[item.id] = nil }

    @discardableResult
    func save(_ item: ConnectionItem) -> Bool {
        guard let draft = drafts[item.id] else { return true }
        let old = ConnectionDraft(item, hasSecret: passwords.contains(item.id))
        let before = connections.map { ($0, Snapshot($0)) }
        do {
            try draft.apply(to: item)
            // 换到别人占着的数字，就和它对调
            if item.slot > 0, item.slot != old.slot {
                connections.first { $0.slot == item.slot && $0.id != item.id }?.slot = old.slot
            }
            try writeSecret(draft, old: old, id: item.id)
            try saveContext()
        } catch {
            context.rollback()
            before.forEach { $1.write(to: $0) }     // rollback 不会改回内存里的值
            show(Notice(kind: .error, text: "没有保存：\(error.localizedDescription)"))
            return false
        }
        drafts[item.id] = nil
        failures[item.id] = nil
        reload()
        return true
    }

    @discardableResult
    func addNew() -> Bool {
        let item = ConnectionItem(name: "", host: "")
        let before = connections.map { ($0, Snapshot($0)) }
        do {
            try newDraft.apply(to: item)
            if item.slot > 0 { connections.first { $0.slot == item.slot }?.slot = 0 }
            context.insert(item)
            try writeSecret(newDraft, old: ConnectionDraft(), id: item.id)
            try saveContext()
        } catch {
            context.rollback()
            before.forEach { $1.write(to: $0) }
            try? passwords.delete(item.id)
            show(Notice(kind: .error, text: "没有添加：\(error.localizedDescription)"))
            return false
        }
        newDraft = ConnectionDraft()
        panel = .closed
        clearFilters()
        reload()
        selectedID = item.id
        return true
    }

    /// 照着一条再建一条，连密码一起，然后打开面板改地址。
    func duplicate(_ item: ConnectionItem) {
        if drafts[item.id] != nil, !save(item) { return }
        let copy = ConnectionItem(
            name: "\(item.displayName) 副本", host: item.host, user: item.user, port: item.port, sshKeyPath: item.sshKeyPath,
            sshOptions: item.sshOptions, tags: item.tags, resolvedAddress: item.resolvedAddress)
        do {
            if passwords.contains(item.id), let secret = try passwords.password(for: item.id) { try passwords.save(secret, for: copy.id) }
            context.insert(copy)
            try saveContext()
        } catch {
            context.rollback()
            try? passwords.delete(copy.id)
            show(Notice(kind: .error, text: "没有创建副本：\(error.localizedDescription)"))
            return
        }
        reload()
        if !visible.contains(copy) { clearFilters() }
        selectedID = copy.id
        panel = .edit
    }

    /// 没被占用的最小数字
    var freeSlot: Int? {
        let used = Set(connections.map(\.slot))
        return (1...9).first { !used.contains($0) }
    }

    /// 固定到第一个空着的数字，或者取消固定。
    func togglePin(_ item: ConnectionItem) {
        let old = item.slot
        guard let new = old > 0 ? 0 : freeSlot else {
            show(Notice(text: "⌘1–⌘9 都有了。在编辑里选一个数字，可以换掉原来的"))
            return
        }
        item.slot = new
        do { try saveContext() } catch {
            context.rollback()
            item.slot = old
            show(Notice(kind: .error, text: "没有保存：\(error.localizedDescription)"))
            return
        }
        if var draft = drafts[item.id] {        // 别让没保存的修改把它改回去
            draft.slot = new
            setDraft(draft, for: item)
        }
        selectedID = item.id
        reload()
        show(Notice(text: new > 0 ? "已固定，按 ⌘\(new) 连接" : "已取消固定"))
    }

    /// 把固定的一条挪到第几个。数字跟着位置走，用的还是原来那几个。
    /// list 是眼前看到的固定连接；筛选时，没显示的那些次序不变。
    func movePinned(_ item: ConnectionItem, to index: Int, in list: [ConnectionItem]) {
        let pinned = connections.filter { $0.slot > 0 }
        let rest = list.filter { $0 !== item }
        guard item.slot > 0, !rest.isEmpty, list.firstIndex(of: item) != index else { return }
        var order = pinned.filter { $0 !== item }
        let at = index < rest.count ? order.firstIndex(of: rest[max(index, 0)]) : order.firstIndex(of: rest[rest.count - 1]).map { $0 + 1 }
        order.insert(item, at: at ?? order.count)

        let old = pinned.map { ($0, $0.slot) }
        for (one, slot) in zip(order, pinned.map(\.slot)) { one.slot = slot }
        do { try saveContext() } catch {
            context.rollback()
            old.forEach { $0.slot = $1 }
            show(Notice(kind: .error, text: "没有保存：\(error.localizedDescription)"))
            return
        }
        for (one, slot) in old {
            if var draft = drafts[one.id], draft.slot == slot {
                draft.slot = one.slot
                setDraft(draft, for: one)
            }
        }
        selectedID = item.id
        reload()
    }

    /// 键盘和菜单用：上移或下移一位
    func movePinned(_ item: ConnectionItem, by step: Int) {
        let list = visible.filter { $0.slot > 0 }
        guard let i = list.firstIndex(of: item), list.indices.contains(i + step) else { return }
        movePinned(item, to: i + step, in: list)
    }

    private func writeSecret(_ draft: ConnectionDraft, old: ConnectionDraft, id: UUID) throws {
        if draft.auth != .standard, !draft.secret.isEmpty {
            try passwords.save(draft.secret, for: id)
        } else if draft.auth != old.auth {
            try passwords.delete(id)    // 换了登录方式，旧密码不能当口令用，反过来也一样
        }
    }

    var hasUnsavedWork: Bool { !drafts.isEmpty || newDraft != ConnectionDraft() }

    // MARK: - 删除和撤销

    func delete(_ item: ConnectionItem) {
        let items = visible
        let next = items.firstIndex(of: item).flatMap { i in items.indices.contains(i + 1) ? items[i + 1] : items.prefix(i).last }
        remove([item], text: "已删除「\(item.displayName)」", then: next?.id)
    }

    private func remove(_ items: [ConnectionItem], text: String, then next: UUID?) {
        finishPendingDeletes()
        let copies = items.map { Snapshot($0) }
        do {
            items.forEach(context.delete)
            try saveContext()
        } catch {
            context.rollback()
            show(Notice(kind: .error, text: "没有删除：\(error.localizedDescription)"))
            return
        }
        copies.forEach { drafts[$0.id] = nil }
        pendingSecrets = copies.map(\.id)
        reload()
        selectedID = next
        if connections.isEmpty, panel == .edit { panel = .closed }

        undoManager?.registerUndo(withTarget: self) { $0.restore(copies) }
        undoManager?.setActionName("删除连接")
        show(Notice(text: text, actions: [.init(title: "撤销") { [weak self] in self?.restore(copies) }]))
    }

    private func restore(_ copies: [Snapshot]) {
        // 按钮和 ⌘Z 都能到这里，只恢复一次
        guard !copies.isEmpty, copies.allSatisfy({ pendingSecrets.contains($0.id) }) else { return }
        let used = Set(connections.map(\.slot))
        for copy in copies {
            let item = copy.makeItem()
            if used.contains(item.slot) { item.slot = 0 }
            context.insert(item)
        }
        do { try saveContext() } catch {
            context.rollback()
            show(Notice(kind: .error, text: "没能撤销：\(error.localizedDescription)"))
            return
        }
        pendingSecrets = []
        undoManager?.removeAllActions(withTarget: self)
        reload()
        selectedID = copies.first?.id
        dismissNotice()
    }

    /// 撤销的机会过去了，才真正删掉密码。退出前也要调用。
    func finishPendingDeletes() {
        let ids = pendingSecrets
        pendingSecrets = []
        undoManager?.removeAllActions(withTarget: self)
        for id in ids {
            do { try passwords.delete(id) } catch {
                NSLog("SSHDock: 没能从钥匙串删除密码：%@", error.localizedDescription)
            }
        }
    }

    private struct Snapshot {
        let id: UUID, name: String, host: String, user: String?, port: Int, key: String?, options: String?
        let tags: [String], slot: Int, resolved: String?, used: Date?, created: Date, updated: Date

        init(_ i: ConnectionItem) {
            id = i.id; name = i.name; host = i.host; user = i.user; port = i.port; key = i.sshKeyPath
            options = i.sshOptions; tags = i.tags; slot = i.slot; resolved = i.resolvedAddress
            used = i.lastUsedAt; created = i.createdAt; updated = i.updatedAt
        }

        func write(to i: ConnectionItem) {
            guard i.updatedAt != updated || i.slot != slot || i.host != host else { return }
            i.name = name; i.host = host; i.user = user; i.port = port; i.sshKeyPath = key
            i.sshOptions = options; i.tags = tags; i.slot = slot; i.resolvedAddress = resolved
            i.updatedAt = updated
        }

        func makeItem() -> ConnectionItem {
            ConnectionItem(id: id, name: name, host: host, user: user, port: port, sshKeyPath: key, sshOptions: options,
                           tags: tags, slot: slot, resolvedAddress: resolved, lastUsedAt: used, createdAt: created, updatedAt: updated)
        }
    }

    // MARK: - 从 ssh config 导入

    func isImported(_ host: SSHConfigHost) -> Bool {
        connections.contains { $0.host == host.alias && $0.user == nil && $0.port == 22 }
    }

    func beginImport() {
        do {
            importHosts = try SSHConfig.hosts(in: configURL)
            importError = importHosts.isEmpty ? "里面没有可以导入的主机" : nil
        } catch {
            importHosts = []
            importError = error.localizedDescription
        }
        importSelection = Set(importHosts.filter { !isImported($0) }.map(\.alias))
        panel = .importing
    }

    func importSelected() {
        let chosen = importHosts.filter { importSelection.contains($0.alias) && !isImported($0) }
        guard !chosen.isEmpty else { return }
        let items = chosen.map { ConnectionItem(name: $0.alias, host: $0.alias, resolvedAddress: $0.address) }
        do {
            items.forEach(context.insert)
            try saveContext()
        } catch {
            context.rollback()
            show(Notice(kind: .error, text: "没有导入：\(error.localizedDescription)"))
            return
        }
        panel = .closed
        clearFilters()
        reload()
        selectedID = items.first?.id
        show(Notice(text: "已导入 \(items.count) 条"))
    }

    // MARK: - 备份

    private var archive: ConnectionArchive { ConnectionArchive(connections: connections.map { .init($0) }) }

    /// 每次存盘后更新当天的备份。备份写不成不影响使用，但要让人知道。
    private func backUp() {
        guard let backups else { return }
        do {
            let items = try context.fetch(FetchDescriptor<ConnectionItem>())
            try backups.save(ConnectionArchive(connections: items.map { .init($0) }))
        } catch {
            NSLog("SSHDock: 自动备份失败：%@", error.localizedDescription)
            if notice == nil { show(Notice(kind: .error, text: "连接已保存，但自动备份没写成：\(error.localizedDescription)")) }
        }
    }

    func exportBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "SSHDock 连接.json"
        panel.message = "不含密码。私钥只记下路径。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try archive.write(to: url)
            show(Notice(text: "已导出 \(connections.count) 条"))
        } catch {
            show(Notice(kind: .error, text: "没有导出：\(error.localizedDescription)"))
        }
    }

    func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "选一份备份。已经有的连接保持不变。"
        if let backups, backups.latest != nil { panel.directoryURL = backups.url }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { restore(try ConnectionArchive(contentsOf: url)) } catch {
            show(Notice(kind: .error, text: "没有导入：\(error.localizedDescription)"))
        }
    }

    /// 只加缺的，不改已有的：同一条，或名称和地址都一样的，跳过。
    func restore(_ archive: ConnectionArchive) {
        var ids = Set(connections.map(\.id)), slots = Set(connections.map(\.slot))
        var seen = Set(connections.map { "\($0.sshAddress.text)\n\($0.name)" })
        var added: [ConnectionItem] = []
        do {
            for record in archive.connections {
                let item = record.makeItem()
                do { _ = try SSHCommandGenerator.generateSSHArguments(for: item) } catch {
                    throw DraftError(message: "「\(item.displayName)」\(error.localizedDescription)")
                }
                guard !ids.contains(item.id), seen.insert("\(item.sshAddress.text)\n\(item.name)").inserted else { continue }
                ids.insert(item.id)
                if item.slot > 0, !slots.insert(item.slot).inserted { item.slot = 0 }
                added.append(item)
            }
            added.forEach(context.insert)
            try saveContext()
        } catch {
            context.rollback()
            show(Notice(kind: .error, text: "没有导入：\(error.localizedDescription)"))
            return
        }
        clearFilters()
        reload()
        let skipped = archive.connections.count - added.count
        show(Notice(text: added.isEmpty ? "备份里的连接都已经在列表里"
            : "已导入 \(added.count) 条" + (skipped > 0 ? "，跳过已有的 \(skipped) 条" : "")))
    }

    // MARK: - 提示

    func show(_ new: Notice) {
        noticeTimer?.cancel()
        if !pendingSecrets.isEmpty, new.actions.first?.title != "撤销" { finishPendingDeletes() }
        notice = new
        guard new.kind == .info else { return }     // 出错的要留到被看见
        let seconds = new.actions.isEmpty ? 2.0 : 12.0
        noticeTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.dismissNotice() }
        }
    }

    func dismissNotice() {
        noticeTimer?.cancel()
        notice = nil
        finishPendingDeletes()
    }

    private func saveContext() throws {
        try context.save()
        backUp()
    }
}
