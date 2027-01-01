// Theme.swift
// SSHDock
//
// 颜色只按用途取（底、面、字、线、强调……）。加一套配色，就在 all 里加一行。
// ThemeTests 会检查每套的对比度：正文 4.5:1，控件和图标 3:1。

import SwiftUI

nonisolated struct Palette: Equatable, Sendable {
    /// 底
    let bg: UInt32
    /// 面：右侧面板、悬停
    let surface: UInt32
    /// 选中
    let selected: UInt32
    let text: UInt32
    let secondary: UInt32
    /// 分隔线，只分区，不表示控件
    let line: UInt32
    /// 输入框和按钮的边线
    let control: UInt32
    /// 只给主操作和焦点
    let accent: UInt32
    let onAccent: UInt32
    let danger: UInt32
}

nonisolated struct Theme: Identifiable, Equatable, Sendable {
    let name: String
    let dark: Palette
    let light: Palette
    var id: String { name }

    func palette(_ scheme: ColorScheme) -> Palette { scheme == .dark ? dark : light }
    static func named(_ name: String) -> Theme { all.first { $0.name == name } ?? all[0] }

    static let all: [Theme] = [
        Theme(name: "石墨",
              dark: Palette(bg: 0x161617, surface: 0x1C1C1E, selected: 0x29292C, text: 0xF2F2F3, secondary: 0xA0A0A6, line: 0x2A2A2D, control: 0x717178, accent: 0xF2F2F3, onAccent: 0x161617, danger: 0xFF938A),
              light: Palette(bg: 0xFFFFFF, surface: 0xF7F7F8, selected: 0xECECEE, text: 0x18181A, secondary: 0x66666C, line: 0xE4E4E7, control: 0x8A8A91, accent: 0x18181A, onAccent: 0xFFFFFF, danger: 0xB3261E)),
        Theme(name: "雾蓝",
              dark: Palette(bg: 0x14171B, surface: 0x1A1E23, selected: 0x262C34, text: 0xEEF1F4, secondary: 0x9AA4AF, line: 0x272D34, control: 0x6C7782, accent: 0x8AB4E8, onAccent: 0x0E1A28, danger: 0xFF938A),
              light: Palette(bg: 0xFCFDFE, surface: 0xF4F7F9, selected: 0xE6ECF1, text: 0x161B20, secondary: 0x5C6771, line: 0xDFE5EA, control: 0x808B95, accent: 0x2B62A0, onAccent: 0xFFFFFF, danger: 0xB3261E)),
        Theme(name: "松绿",
              dark: Palette(bg: 0x141816, surface: 0x1A1F1C, selected: 0x262D29, text: 0xEEF2EF, secondary: 0x9BA69F, line: 0x272E2A, control: 0x6C7871, accent: 0x86C2A2, onAccent: 0x0D1F16, danger: 0xFF938A),
              light: Palette(bg: 0xFCFDFC, surface: 0xF4F7F5, selected: 0xE6ECE8, text: 0x161B18, secondary: 0x5B6760, line: 0xDFE5E1, control: 0x7F8B84, accent: 0x28694A, onAccent: 0xFFFFFF, danger: 0xB3261E)),
        Theme(name: "酒红",
              dark: Palette(bg: 0x181516, surface: 0x1F1B1C, selected: 0x2E2729, text: 0xF3EFF0, secondary: 0xAAA0A2, line: 0x2F292B, control: 0x7B7174, accent: 0xDD9AA8, onAccent: 0x2A0F16, danger: 0xFFB27A),
              light: Palette(bg: 0xFEFDFD, surface: 0xF8F5F5, selected: 0xEEE8E9, text: 0x1C1718, secondary: 0x6A6062, line: 0xE7E0E1, control: 0x8D8285, accent: 0x8C2F45, onAccent: 0xFFFFFF, danger: 0xA3450A)),
        Theme(name: "暖沙",
              dark: Palette(bg: 0x181715, surface: 0x1E1D1A, selected: 0x2C2A26, text: 0xF2F0EB, secondary: 0xA7A399, line: 0x2D2B27, control: 0x77736A, accent: 0xD6B98A, onAccent: 0x241A0A, danger: 0xFF938A),
              light: Palette(bg: 0xFEFDFB, surface: 0xF7F6F2, selected: 0xECEBE4, text: 0x1B1A17, secondary: 0x66625A, line: 0xE5E3DB, control: 0x8A867C, accent: 0x7A5A22, onAccent: 0xFFFFFF, danger: 0xB3261E))
    ]
}

nonisolated enum Appearance: String, CaseIterable, Identifiable {
    case system = "跟随系统", light = "浅色", dark = "深色"
    var id: String { rawValue }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

extension EnvironmentValues {
    @Entry var palette = Theme.all[0].dark
}

/// 给一个窗口套上当前配色。
private struct Themed: ViewModifier {
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let palette = Theme.named(settings.themeName).palette(scheme)
        content
            .environment(\.palette, palette)
            .foregroundStyle(Color(rgb: palette.text))
            .tint(Color(rgb: palette.accent))
            .font(.system(size: 13))
            .background(Color(rgb: palette.bg))
    }
}

extension View {
    func themed() -> some View { modifier(Themed()) }
}
