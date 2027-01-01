// AddressTests.swift
// SSHDockTests

import Testing
import Foundation
import SwiftUI
@testable import SSHDock

struct AddressTests {

    @Test(arguments: [
        ("10.0.0.12", nil, "10.0.0.12", 22),
        ("ubuntu@10.0.0.12:2222", "ubuntu", "10.0.0.12", 2222),
        ("ssh://root@web.test:2200/", "root", "web.test", 2200),
        ("root@[fe80::1]:2222", "root", "fe80::1", 2222),
        ("root＠web。test：2200", "root", "web.test", 2200),
        ("fe80::1", nil, "fe80::1", 22),
        ("DOMAIN@user@host", "DOMAIN@user", "host", 22)
    ] as [(String, String?, String, Int)])
    func readsAddress(_ text: String, _ user: String?, _ host: String, _ port: Int) throws {
        let address = try SSHAddress(parsing: text)
        #expect(address.user == user && address.host == host && address.port == port)
        #expect(try SSHAddress(parsing: address.text) == address)
    }

    @Test func readsWholeCommand() throws {
        let a = try SSHAddress(parsing: #"ssh -vA -p 2222 -i "~/.ssh/my key" -o "ProxyCommand=nc %h %p" -J jump ubuntu@10.0.0.12"#)
        #expect(a.text == "ubuntu@10.0.0.12:2222" && a.keyPath == "~/.ssh/my key")
        #expect(a.options == ["-vA", "-o", "ProxyCommand=nc %h %p", "-J", "jump"])
        let b = try SSHAddress(parsing: "ssh -p22 -lroot host -p 2200")   // 选项可以写在主机后面
        #expect(b.user == "root" && b.port == 2200)
    }

    @Test(arguments: [
        ("", SSHAddress.ParseError.empty), ("host:99999", .badPort("99999")), ("host:abc", .badPort("abc")),
        ("user@", .noHost), ("ssh -p", .missingValue("-p")), ("ssh -v", .noHost),
        ("ssh host uptime -a", .remoteCommand("uptime -a")), ("ssh 'host", .badQuotes)
    ])
    func explainsMistakes(_ text: String, _ error: SSHAddress.ParseError) {
        #expect(throws: error) { try SSHAddress(parsing: text) }
    }
}

struct SSHConfigTests {

    private func folder(_ files: [String: String]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "SSHDockTests-\(UUID().uuidString)")
        for (name, text) in files {
            let file = url.appending(path: name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file, atomically: true, encoding: .utf8)
        }
        return url
    }

    @Test func listsHostsLikeSSHDoes() throws {
        let root = try folder([
            "config": """
            # comment
            Include conf.d/*
            Host robot lab-*
                HostName 10.0.0.12   # trailing
                Port=2222
            Host robot
                User first
                Port 9
            Host *.corp !skip.corp a.corp
                User corp
            Host "quoted"
                HostName %h.example.test
            Match host robot exec "touch /tmp/never"
                User hijack
            Host robot
                User second
            Host *
                User fallback
            """,
            "conf.d/work": "Host work\n  HostName work.test\n  User me\n"
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let hosts = try SSHConfig.hosts(in: root.appending(path: "config"))
        #expect(hosts.map(\.alias) == ["work", "robot", "a.corp", "quoted"])
        #expect(hosts.map(\.address) == ["me@work.test", "first@10.0.0.12:2222", "corp@a.corp", "fallback@quoted.example.test"])
    }

    /// 和系统的 ssh -G 对一遍。
    @Test func agreesWithSSH() async throws {
        let root = try folder(["config": "Host a b\n Port 2201\nHost b\n HostName real.test\n User u\nHost *\n User z\n HostName %h.lan\n"])
        defer { try? FileManager.default.removeItem(at: root) }
        let config = root.appending(path: "config")
        for host in try SSHConfig.hosts(in: config) {
            let actual = await SSHCommandGenerator.actualHost(sshArguments: ["-F", config.path, host.alias])
            #expect(try SSHAddress(parsing: host.address).host == actual)
        }
    }

    @Test func selfIncludeStops() throws {
        let root = try folder(["config": "Host x\nInclude config\n"])
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(try SSHConfig.hosts(in: root.appending(path: "config")).map(\.alias) == ["x"])
    }

    @Test func missingFileSaysSo() {
        #expect(throws: SSHConfig.ReadError.self) { try SSHConfig.hosts(in: URL(fileURLWithPath: "/nope/config")) }
    }
}

struct ThemeTests {

    private func luminance(_ rgb: UInt32) -> Double {
        let c = [16, 8, 0].map { shift -> Double in
            let v = Double(rgb >> UInt32(shift) & 255) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }

    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    @Test(arguments: Theme.all.flatMap { [($0.name + " 深", $0.dark), ($0.name + " 浅", $0.light)] })
    func isReadable(_ name: String, _ p: Palette) {
        for base in [p.bg, p.surface, p.selected] {
            #expect(contrast(p.text, base) >= 4.5, "\(name) 正文")
            #expect(contrast(p.secondary, base) >= 4.5, "\(name) 次要字")
        }
        for base in [p.bg, p.surface] {
            #expect(contrast(p.danger, base) >= 4.5, "\(name) 危险")
            #expect(contrast(p.control, base) >= 3, "\(name) 控件线")
            #expect(contrast(p.accent, base) >= 3, "\(name) 强调")
        }
        #expect(contrast(p.onAccent, p.accent) >= 4.5, "\(name) 按钮字")
    }
}
