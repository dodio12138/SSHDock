// ConnectionList.swift
// SSHDock

import SwiftUI

/// 现在选中谁。每一行自己来读：LazyVStack 插入新行时会漏掉旧行的更新，靠它转告，几行会同时显示成选中。
@Observable
final class RowHighlight { var id: UUID? }

struct ConnectionList: View {
    @Bindable var model: AppModel
    @State private var width: CGFloat = 940
    @State private var highlight = RowHighlight()
    /// 正在拖的那一条，和它离开原位多远
    @State private var drag: (id: UUID, y: CGFloat)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let items = model.visible
        let current = model.selection
        let pinned = items.filter { $0.slot > 0 }
        let others = items.filter { $0.slot == 0 }

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !pinned.isEmpty { section("固定", pinned) }
                    if !others.isEmpty { section(pinned.isEmpty ? nil : "其他", others) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .background(ThinScroller())
            }
            .onChange(of: current?.id, initial: true) { _, id in
                highlight.id = id
                if let id { proxy.scrollTo(id) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder
    private func section(_ title: String?, _ items: [ConnectionItem]) -> some View {
        if let title {
            FieldLabel(title)
                .padding(.init(top: 16, leading: 8, bottom: 4, trailing: 0))
                .accessibilityAddTraits(.isHeader)
        } else {
            Color.clear.frame(height: 8)
        }
        ForEach(items, id: \.id) { item in
            ConnectionRow(model: model, item: item, highlight: highlight,
                          showsTags: width >= 700, showsTime: width >= 480,
                          reorder: reorder(item))
                .offset(y: offset(item, in: items))
                .animation(reduceMotion || item.id == drag?.id ? nil : .easeOut(duration: 0.15), value: target(in: items))
                .zIndex(item.id == drag?.id ? 1 : 0)
        }
    }

    // MARK: 拖动固定的连接

    private func reorder(_ item: ConnectionItem) -> ConnectionRow.Reorder {
        .init(moved: { drag = (item.id, $0) }, ended: {
            let items = model.visible.filter { $0.slot > 0 }    // 松手时再看，行可能是早先画的
            let index = target(in: items)
            var still = Transaction()
            still.disablesAnimations = true     // 已经在新位置上了，换次序时不再动
            withTransaction(still) {
                drag = nil
                if let index { model.movePinned(item, to: index, in: items) }
            }
        })
    }

    /// 松手会落在第几个
    private func target(in items: [ConnectionItem]) -> Int? {
        guard let drag, let from = items.firstIndex(where: { $0.id == drag.id }) else { return nil }
        return min(max(from + Int((drag.y / Metrics.row).rounded()), 0), items.count - 1)
    }

    private func offset(_ item: ConnectionItem, in items: [ConnectionItem]) -> CGFloat {
        guard let drag, let to = target(in: items), let from = items.firstIndex(where: { $0.id == drag.id }),
              let i = items.firstIndex(of: item) else { return 0 }
        if i == from { return min(max(drag.y, -CGFloat(from) * Metrics.row), CGFloat(items.count - 1 - from) * Metrics.row) }
        if i > from, i <= to { return -Metrics.row }
        if i < from, i >= to { return Metrics.row }
        return 0
    }
}

struct ConnectionRow: View {
    let model: AppModel
    let item: ConnectionItem
    let highlight: RowHighlight
    let showsTags: Bool
    let showsTime: Bool
    struct Reorder { let moved: (CGFloat) -> Void; let ended: () -> Void }
    let reorder: Reorder
    private var isSelected: Bool { highlight.id == item.id }

    @Environment(\.palette) private var palette
    @State private var hovering = false

    var body: some View {
        Button(action: click) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text(item.displayName).font(.system(size: 14, weight: .medium)).lineLimit(1).help(item.displayName)
                    if model.drafts[item.id] != nil {
                        Circle().fill(Color(rgb: palette.accent)).frame(width: 6, height: 6)
                            .help("有没保存的修改").accessibilityLabel("有没保存的修改")
                    }
                    if let failure = model.failures[item.id] { FailureMark(failure: failure) }
                }
                .frame(width: showsTags ? 232 : showsTime ? 168 : 128, alignment: .leading)

                Text(item.address).font(.system(size: 12, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .help(item.address)
                    .foregroundStyle(Color(rgb: palette.secondary))
                    .frame(maxWidth: .infinity, alignment: .leading)

                if showsTags {
                    Text(item.tags.joined(separator: "  ")).font(.system(size: 12)).lineLimit(1)
                        .foregroundStyle(Color(rgb: palette.secondary))
                        .frame(width: 120, alignment: .leading)
                }
                HStack(spacing: 12) {
                    if showsTime { LastUsed(date: item.lastUsedAt).frame(width: 72, alignment: .trailing) }
                    // 选中时这里变成「连接」按钮，快捷键留在原处，时间不受影响
                    Text(item.slot > 0 ? "⌘\(item.slot)" : "").font(.system(size: 12).monospacedDigit())
                        .frame(width: 76, alignment: .trailing)
                        .opacity(isSelected ? 0 : 1)
                }
                .foregroundStyle(Color(rgb: palette.secondary))
            }
            .padding(.horizontal, 8)
            .frame(height: Metrics.row)
            .background(Color(rgb: isSelected ? palette.selected : palette.surface).opacity(isSelected || hovering ? 1 : 0),
                        in: .rect(cornerRadius: Metrics.rowRadius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .highPriorityGesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .global)
                .onChanged { reorder.moved($0.translation.height) }
                .onEnded { _ in reorder.ended() },
            including: item.slot > 0 ? .all : .subviews)
        .accessibilityLabel("\(item.displayName)，\(item.address)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .overlay(alignment: .trailing) {
            if isSelected {
                Button { connect() } label: {
                    HStack(spacing: 6) {
                        Text("连接")
                        if item.slot > 0 { Text("⌘\(item.slot)").font(.system(size: 12).monospacedDigit()).opacity(0.8) }
                    }
                }
                    .buttonStyle(ActionButtonStyle(primary: true))
                    .accessibilityLabel("连接")
                    .disabled(model.launching.contains(item.id))
                    .help("连接 ↩")
                    .padding(.trailing, 6)
            }
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("连接", action: connect)
            Button("编辑") { model.select(item); model.panel = .edit }
            Button(item.slot > 0 ? "取消固定" : model.freeSlot.map { "固定到 ⌘\($0)" } ?? "固定") { model.togglePin(item) }
            Button("创建副本") { model.duplicate(item) }
            Button("复制命令") { model.copyCommand(item) }
            Divider()
            Button("删除", role: .destructive) { model.delete(item) }
        }
    }

    /// 单击选中，双击连接。看点击次数，单击就不用等。
    private func click() {
        if NSApp.currentEvent?.type == .leftMouseUp, NSApp.currentEvent?.clickCount == 2 { connect() } else { model.select(item) }
    }

    private func connect() {
        model.select(item)
        Task { await model.launch(item) }
    }
}

/// 「刚刚」「3 天前」，移上去看确切时间。
struct LastUsed: View {
    let date: Date?

    var body: some View {
        if let date {
            TimelineView(.everyMinute) { _ in
                Text(Self.text(date)).font(.system(size: 12)).lineLimit(1)
            }
            .help(date.formatted(date: .long, time: .shortened))
        } else {
            Text("")
        }
    }

    static func text(_ date: Date, now: Date = Date()) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "刚刚" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
