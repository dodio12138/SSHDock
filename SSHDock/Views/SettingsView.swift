// SettingsView.swift
// SSHDock

import SwiftUI

struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Form {
            Section("外观") {
                Picker("明暗", selection: $settings.appearance) {
                    ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                LabeledContent("配色") {
                    HStack(spacing: 4) { ForEach(Theme.all) { swatch($0) } }
                }
            }

            Section("终端") {
                Picker("打开方式", selection: $settings.preferredTerminal) {
                    ForEach(PreferredTerminal.allCases) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)

                if settings.preferredTerminal == .custom {
                    TextField("应用名称", text: $settings.customTerminalApp, prompt: Text("Ghostty"))
                        .help("需要能打开 .command 文件")
                }
                if settings.preferredTerminal == .iterm {
                    Toggle("开在新标签页", isOn: $settings.opensITermTab)
                }
            }

            Section("随时叫出") {
                LabeledContent("全局快捷键") { HotKeyRecorder() }
                LoginItemToggle()
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .navigationTitle("设置")
    }

    private func swatch(_ theme: Theme) -> some View {
        let palette = theme.palette(scheme)
        let on = settings.themeName == theme.name
        return Button { settings.themeName = theme.name } label: {
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    Color(rgb: palette.bg)
                    Color(rgb: palette.accent)
                }
                .frame(width: 36, height: 22)
                .clipShape(.rect(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(rgb: palette.control)))
                Text(theme.name).font(.system(size: 12)).fontWeight(on ? .semibold : .regular).foregroundStyle(.primary)
            }
            .padding(6)
            .background(Color.primary.opacity(on ? 0.1 : 0), in: .rect(cornerRadius: Metrics.rowRadius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
