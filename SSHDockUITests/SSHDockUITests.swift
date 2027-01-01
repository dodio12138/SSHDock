//
//  SSHDockUITests.swift
//  SSHDockUITests
//
//  Created by LevyZhang on 16/04/2026.
//
//  会启动 App 并占用键盘和鼠标，跑的时候不要操作电脑。

import XCTest

final class SSHDockUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launchIsolated() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SSHDOCK_IN_MEMORY"] = "1"   // 不碰真实数据
        app.launch()
        return app
    }

    @MainActor
    private func add(_ address: String, to app: XCUIApplication) {
        app.typeKey("n", modifierFlags: .command)
        let field = app.textFields["地址"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.typeText(address)           // 打开时焦点就在地址
        // 开着拼音时还没选字就点按钮，也要用眼前看到的内容
        app.buttons["添加"].click()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testAddSearchAndDelete() throws {
        let app = launchIsolated()
        add("root@host.test:2222", to: app)
        add("web.test", to: app)
        app.buttons["host.test，root@host.test:2222"].click()
        app.typeKey(.delete, modifierFlags: [.command, .shift])
        XCTAssertTrue(app.buttons["撤销"].waitForExistence(timeout: 3))
        app.buttons["撤销"].click()
        XCTAssertTrue(app.buttons["host.test，root@host.test:2222"].waitForExistence(timeout: 3))
    }

    /// 关掉主窗口后，菜单栏里仍然能找到每台机器，也能把窗口打开。
    @MainActor
    func testMenuBarPanel() throws {
        let app = launchIsolated()
        add("host.test", to: app)
        app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click()
        app.menuBars.statusItems.firstMatch.click()
        if !app.buttons["连接 host.test，host.test"].waitForExistence(timeout: 3) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "menubar-missing"; shot.lifetime = .keepAlways; add(shot)
        }
        XCTAssertTrue(app.buttons["连接 host.test，host.test"].waitForExistence(timeout: 3))
        app.typeKey(.escape, modifierFlags: [])         // 关掉再开，一次就要能打开
        XCTAssertTrue(app.buttons["打开 SSHDock"].waitForNonExistence(timeout: 3))
        app.menuBars.statusItems.firstMatch.click()
        XCTAssertTrue(app.buttons["打开 SSHDock"].waitForExistence(timeout: 3))
        app.typeText("zzz")                             // 焦点在搜索框
        XCTAssertTrue(app.staticTexts["没有匹配的连接"].waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "menubar"; shot.lifetime = .keepAlways; add(shot)
        app.buttons["打开 SSHDock"].click()
        XCTAssertTrue(app.buttons["新建连接"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["打开 SSHDock"].exists)   // 面板随之关上
    }

    /// ⇧⌘P 固定，⌘F 从编辑面板回到搜索。
    @MainActor
    func testPinAndFind() throws {
        let app = launchIsolated()
        add("host.test", to: app)
        app.typeKey("p", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.staticTexts["固定"].waitForExistence(timeout: 3))
        app.typeKey("e", modifierFlags: .command)
        let tags = app.textFields["标签"].firstMatch
        XCTAssertTrue(tags.waitForExistence(timeout: 3))
        tags.click()
        app.typeKey("f", modifierFlags: .command)
        app.typeText("zzz")
        XCTAssertTrue(app.buttons["用它新建"].waitForExistence(timeout: 3))
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("p", modifierFlags: [.command, .shift])
        XCTAssertTrue(app.staticTexts["固定"].waitForNonExistence(timeout: 3))
    }

    /// 拖动固定的连接换次序，键盘也能换。
    @MainActor
    func testReorderPinned() throws {
        let app = launchIsolated()
        for host in ["web.test", "two.test", "three.test"] {
            add(host, to: app)
            app.typeKey("p", modifierFlags: [.command, .shift])
        }
        func rows() -> [String] {
            app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[a-z]+\\.test，[a-z]+\\.test")).allElementsBoundByIndex
                .sorted { $0.frame.minY < $1.frame.minY }.map { String($0.label.prefix { $0 != "." }) }
        }
        XCTAssertEqual(rows(), ["web", "two", "three"])
        let from = app.buttons["three.test，three.test"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        from.press(forDuration: 0.2, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -80)), withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertEqual(rows(), ["three", "web", "two"])
        app.typeKey(.downArrow, modifierFlags: [.command, .option])
        XCTAssertEqual(rows(), ["web", "three", "two"])
    }

    /// 主窗口关着，从快速搜索新建也能把它打开。
    @MainActor
    func testNewFromMenuBarWithWindowClosed() throws {
        let app = launchIsolated()
        app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(app.windows.firstMatch.waitForNonExistence(timeout: 3))
        app.menuBars.statusItems.firstMatch.click()
        let new = app.buttons["新建连接"].firstMatch
        XCTAssertTrue(new.waitForExistence(timeout: 3))
        new.click()
        XCTAssertTrue(app.textFields["地址"].firstMatch.waitForExistence(timeout: 3))
    }

    /// 录一个全局快捷键，按下就弹出搜索，esc 关掉。
    @MainActor
    func testGlobalShortcut() throws {
        let app = launchIsolated()
        add("host.test", to: app)
        // 开着中文输入法时 XCTest 打不出 ⌘, ，从菜单打开
        app.menuBars.menuBarItems["SSHDock"].click()
        app.menuBars.menuItems["设置…"].click()
        let recorder = app.buttons["全局快捷键"].firstMatch
        XCTAssertTrue(recorder.waitForExistence(timeout: 5))
        recorder.click()
        app.typeKey("j", modifierFlags: [.control, .option, .command])
        let remove = app.buttons["去掉快捷键"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        XCTAssertEqual(recorder.value as? String, "⌃⌥⌘J")
        defer { if remove.exists { remove.click() } }

        let row = app.buttons["连接 host.test，host.test"].firstMatch
        XCTAssertFalse(row.exists)
        app.typeKey("j", modifierFlags: [.control, .option, .command])
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "quick"; shot.lifetime = .keepAlways; add(shot)
        app.typeText("zzz")                             // 焦点在搜索框
        XCTAssertTrue(app.staticTexts["没有匹配的连接"].waitForExistence(timeout: 3))
        // 先清空，再关掉；开着拼音时，第一下只取消还没选的字
        let search = app.staticTexts["没有匹配的连接"]
        for _ in 0..<3 where search.exists || row.exists { app.typeKey(.escape, modifierFlags: []) }
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
        XCTAssertFalse(search.exists)
    }

    /// 开着拼音输入法，能打出中文，也不丢字母。没开时打出来的就是字母。
    @MainActor
    func testComposing() throws {
        let app = launchIsolated()
        app.typeKey("n", modifierFlags: .command)
        let address = app.textFields["地址"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        app.typeText("root@host.test")
        XCTAssertEqual(address.value as? String, "root@host.test")
        let name = app.textFields["名称"].firstMatch
        name.click()
        app.typeText("ceshi ")
        XCTAssertTrue(["测试", "ceshi "].contains(name.value as? String))
    }
}
