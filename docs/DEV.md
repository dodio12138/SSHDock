# 开发说明

## 构建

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

改图标就改 `scripts/make-icon.swift`，再运行文件开头写的命令。各版本的变化见 [CHANGELOG.md](../CHANGELOG.md)。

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

界面规范和加配色的方法见 [UI.md](UI.md)。

## 密码和数据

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
