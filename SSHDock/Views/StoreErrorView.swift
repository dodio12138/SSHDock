// StoreErrorView.swift
// SSHDock

import SwiftUI

/// 数据库打不开时显示。文件原样保留，由用户决定怎么处理。
struct StoreErrorView: View {
    let error: Error

    var body: some View {
        ContentUnavailableView {
            Label("打不开连接数据", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("数据文件没有被改动。可以先备份它，再退出重试。\n\(error.localizedDescription)")
                .textSelection(.enabled)
        } actions: {
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([ConnectionStore.storeURL])
            }
            if FileManager.default.fileExists(atPath: AppEnvironment.backupDirectory.path) {
                Button("打开备份文件夹") { NSWorkspace.shared.open(AppEnvironment.backupDirectory) }
            }
            Button("退出") { NSApp.terminate(nil) }
        }
        .frame(minWidth: 560, minHeight: 360)
    }
}
