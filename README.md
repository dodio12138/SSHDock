<img src="SSHDock/Assets.xcassets/AppIcon.appiconset/icon-128@2x.png" width="96" alt="">

# SSHDock

macOS 上的 SSH 连接列表：打字，回车，连上。 [English](README.en.md)

![macOS](https://img.shields.io/badge/macOS-15.7%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![SwiftUI](https://img.shields.io/badge/SwiftUI-%E2%9C%93-green)

![主窗口](docs/screenshot.png)

## 安装

1. 从 [Releases](https://github.com/dodio12138/SSHDock/releases/latest) 下载 DMG，把 SSHDock 拖进「应用程序」。需要 macOS 15.7 或更高，Intel 和 Apple 芯片都能用。
2. 安装包没有经过苹果公证，第一次打开会被拦下：到 **系统设置 → 隐私与安全性** 里点「仍要打开」。
3. 第一次连接时，macOS 会问是否允许控制终端，点允许。以后在 **隐私与安全性 → 自动化** 里管理。

升级后，macOS 可能会再问一次能不能使用钥匙串里的密码，这也是因为没有公证。

## 功能

- **搜索即连接**：名称、地址、用户名、标签都能搜，中文名可以直接打拼音；第一个结果自动选中，回车就连
- **常用的用数字键**：右键「固定到 ⌘1」，以后按 ⌘1 直接连，最多九台；拖动就能换次序
- **连不上时告诉你怎么办**：说明原因，给出下一步，比如改地址、改登录方式，或复制修复命令
- **粘贴就能新建**：地址栏认得 `user@host:port` 和整条 `ssh -p 2222 -i … user@host` 命令
- **从 `~/.ssh/config` 导入**：只读不写；导入后仍用别名连接，跳板机等设置继续按配置文件生效
- **随时叫出**：设一个全局快捷键，在任何程序里按一下就弹出搜索；可以登录时启动，平时只待在菜单栏
- **菜单栏面板**：同样的搜索和次序，每台机器都在
- **密码存在钥匙串**：连接时直接交给 ssh，不经过命令行和剪贴板
- **自动备份**：有改动的每一天留一份，最近 10 份；也能导出、导入，文件里不含密码
- **创建副本**：地址相近的机器不用从头填，密码一起带过去
- **删除可以撤销**，修改有保存和还原
- **五套配色**，各有深浅两版，可以跟随系统
- 支持 Terminal、iTerm，以及其他能打开 `.command` 文件的终端；iTerm 可以开在新标签页

## 快捷键

| 键 | 作用 |
|----|------|
| ↑ ↓ / ↩ | 选择 / 连接 |
| ⌘1–⌘9 | 连接固定的机器 |
| ⇧⌘P | 固定或取消固定 |
| ⌥⌘↑ / ⌥⌘↓ | 固定的机器上移、下移，也可以直接拖 |
| ⌘F | 回到搜索 |
| ⌘N | 新建 |
| ⌘D | 创建副本 |
| ⌘E | 打开或收起编辑面板 |
| ⇧⌘C | 复制命令 |
| ⇧⌘⌫ | 删除 |
| ⇧⌘I | 从 ssh config 导入 |
| ⌘, | 设置 |

![快速搜索和配色](docs/quick.png)

## 自己构建

需要 Xcode 26 或更高。

```bash
git clone https://github.com/dodio12138/SSHDock.git
cd SSHDock
open SSHDock.xcodeproj
```

打包成 DMG，放进 `release/`：

```bash
scripts/package.sh
```

改图标就改 `scripts/make-icon.swift`，再运行文件开头写的命令。各版本的变化见 [CHANGELOG.md](CHANGELOG.md)。

## 代码结构

```
SSHDock/
├── SSHDockApp.swift        # 入口、窗口、菜单栏、菜单命令
├── ContentView.swift       # 主窗口
├── Models/
│   ├── AppModel.swift          # 全部操作和状态：搜索、连接、编辑、删除、导入
│   ├── ConnectionItem.swift    # 存盘的连接
│   ├── ConnectionDraft.swift   # 正在填、还没保存的内容
│   ├── SSHAddress.swift        # 认地址和 ssh 命令
│   └── AppSettings.swift       # 首选项
├── Services/                   # 数据库、备份、钥匙串、ssh config、命令拼装、终端、失败原因、全局快捷键
└── Views/                      # 列表、面板、菜单栏、快速搜索、设置、控件、配色
```

界面规范和加配色的方法见 [docs/UI.md](docs/UI.md)。

## 安全说明

- 私钥**只保存路径**，不保存内容
- 密码只存在 macOS 钥匙串，不进数据库、命令行、临时文件和剪贴板
- 保存的密码只回答目标主机的密码提示和指定私钥的口令；主机指纹、验证码、跳板机密码由你在终端里回答
- 密码存错时只试一次，避免连续失败被服务器封禁
- 连接数据在 `~/Library/Application Support/SSHDock/`，打不开时只提示，不会删除；自动备份在里面的 `Backups` 文件夹

## 测试与试用

测试只用内存，不碰真实数据。想手动试用又不影响自己的连接，可以指定独立的数据目录：

```bash
SSHDOCK_DATA_DIR=/tmp/sshdock-try /path/to/SSHDock.app/Contents/MacOS/SSHDock
```

## License

[MIT](LICENSE)
