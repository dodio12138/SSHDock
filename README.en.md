<img src="SSHDock/Assets.xcassets/AppIcon.appiconset/icon-128@2x.png" width="96" alt="">

# SSHDock

Your SSH connections on macOS: type, press Return, you're in. [中文](README.md)

![Main window](docs/screenshot.png)

The app itself is in Chinese for now.

## Install

Download the DMG from [Releases](https://github.com/dodio12138/SSHDock/releases/latest) and drag SSHDock to Applications. It needs macOS 15.7 or later.

The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings → Privacy & Security** and click **Open Anyway**. On the first connection, allow it to control your terminal.

## What it does

- **Search and connect** by name, address or tag
- **⌘1–⌘9** for the machines you pin; drag to reorder
- **Open it from anywhere** with a global shortcut, or from the menu bar
- **Add without a form:** paste a whole `ssh` command, or import `~/.ssh/config`
- **When a connection fails**, it says why and offers the next step
- **Passwords stay in the keychain** and only the path of a private key is saved. The list is backed up automatically, without passwords

Works with Terminal, iTerm and other terminals that open `.command` files.

![Quick search and themes](docs/quick.png)

[Changelog](CHANGELOG.md) · [Build it yourself](docs/DEV.md) (both in Chinese) · [MIT](LICENSE)
