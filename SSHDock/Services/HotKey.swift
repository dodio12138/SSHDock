// HotKey.swift
// SSHDock
//
// 全局快捷键。用系统的热键接口注册，不需要「辅助功能」权限，也看不到别的按键。

import AppKit
import Carbon.HIToolbox

nonisolated struct HotKey: Codable, Equatable {
    var code: UInt32
    var modifiers: UInt
    /// 录下时键帽上的字
    var key: String

    var label: String {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        return (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
            + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
    }

    var carbonModifiers: UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: modifiers)
        return UInt32((flags.contains(.control) ? controlKey : 0) | (flags.contains(.option) ? optionKey : 0)
            | (flags.contains(.shift) ? shiftKey : 0) | (flags.contains(.command) ? cmdKey : 0))
    }

    private static let named: [Int: String] = [
        kVK_Space: "空格", kVK_Return: "↩", kVK_Tab: "⇥", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"
    ]

    /// 要带 ⌃、⌥ 或 ⌘，否则会挡住平常打字
    init?(code: UInt16, modifiers: NSEvent.ModifierFlags, characters: String?) {
        let flags = modifiers.intersection([.control, .option, .shift, .command])
        guard !flags.isDisjoint(with: [.control, .option, .command]),
              let key = Self.named[Int(code)] ?? characters?.uppercased().trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return nil }
        self.code = UInt32(code)
        self.modifiers = flags.rawValue
        self.key = key
    }
}

final class HotKeyCenter {
    static let shared = HotKeyCenter()
    var action: () -> Void = {}
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// 换成新的快捷键；nil 表示不要。被别的程序占着时返回 false。
    @discardableResult
    func register(_ hotKey: HotKey?) -> Bool {
        if let registered { UnregisterEventHotKey(registered) }
        registered = nil
        guard let hotKey else { return true }
        if handler == nil {
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                MainActor.assumeIsolated { HotKeyCenter.shared.action() }
                return noErr
            }, 1, &kind, nil, &handler)
        }
        let id = EventHotKeyID(signature: 0x5353_4844, id: 1)     // SSHD
        return RegisterEventHotKey(hotKey.code, hotKey.carbonModifiers, id, GetApplicationEventTarget(),
                                   OptionBits(kEventHotKeyExclusive), &registered) == noErr
    }
}
