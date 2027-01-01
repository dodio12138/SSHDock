<img src="SSHDock/Assets.xcassets/AppIcon.appiconset/icon-128@2x.png" width="96" alt="">

# SSHDock

macOS 上的 SSH 连接列表：打字，回车，连上。 [English](README.en.md)

![主窗口](docs/screenshot.png)

## 安装

从 [Releases](https://github.com/dodio12138/SSHDock/releases/latest) 下载 DMG，把 SSHDock 拖进「应用程序」。需要 macOS 15.7 或更高。

安装包没有经过苹果公证，第一次打开会被拦下：到 **系统设置 → 隐私与安全性** 里点「仍要打开」。第一次连接时，允许它控制终端。

## 能做什么

- **搜到就连**：名称、地址、标签都能搜，中文名可以打拼音
- **常用的按 ⌘1–⌘9**：固定后直接连，拖动换次序
- **随时叫出**：设一个全局快捷键，在任何程序里都能搜；菜单栏里也有
- **新建不用填表**：粘贴整条 `ssh` 命令，或从 `~/.ssh/config` 导入
- **连不上会说原因**，并给出下一步
- **密码只存在钥匙串**，私钥只记路径；列表自动备份，不含密码

支持 Terminal、iTerm 和其他能打开 `.command` 文件的终端。快捷键都写在菜单里。

![快速搜索和配色](docs/quick.png)

[更新说明](CHANGELOG.md) · [自己构建](docs/DEV.md) · [MIT](LICENSE)
