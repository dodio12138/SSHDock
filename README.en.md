<img src="SSHDock/Assets.xcassets/AppIcon.appiconset/icon-128@2x.png" width="96" alt="">

# SSHDock

Your SSH connections on macOS: type, press Return, you're in. [中文](README.md)

![macOS](https://img.shields.io/badge/macOS-15.7%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![SwiftUI](https://img.shields.io/badge/SwiftUI-%E2%9C%93-green)

![Main window](docs/screenshot.png)

The app itself is in Chinese for now.

## Install

1. Download the DMG from [Releases](https://github.com/dodio12138/SSHDock/releases/latest) and drag SSHDock to Applications. It needs macOS 15.7 or later and runs on Intel and Apple silicon.
2. The app is not notarized by Apple, so macOS blocks the first launch. Open **System Settings → Privacy & Security** and click **Open Anyway**.
3. On the first connection, macOS asks whether SSHDock may control your terminal. Click **Allow**.

After an update, macOS may ask again before SSHDock can use passwords in your keychain. This is also because the app is not notarized.

## What it does

- **Search and connect.** Search by name, address, user or tag. The first result is already selected, so Return connects.
- **Call it from anywhere.** Set a global shortcut to open the search over any app. SSHDock can start at login and stay in the menu bar.
- **Number keys.** Right-click a machine to pin it, then connect with ⌘1–⌘9. Drag to reorder.
- **Help when a connection fails.** SSHDock explains why and offers the next step, such as editing the address, changing the login or copying a fix command.
- **Paste to add.** The address field accepts `user@host:port` or a whole `ssh -p 2222 -i … user@host` command.
- **Import from `~/.ssh/config`.** SSHDock only reads the file. It still connects by alias, so jump hosts and other settings keep working.
- **Automatic backups.** One file for each day you change something, the last 10 kept. You can also export and import. Backups never contain passwords.
- **Passwords stay in the keychain.** They go straight to `ssh`, never through the command line or the clipboard.
- **Five colour themes**, each in light and dark.
- Works with Terminal, iTerm (windows or tabs) and other terminals that open `.command` files.

![Quick search and themes](docs/quick.png)

## How passwords are handled

SSHDock acts as the `SSH_ASKPASS` helper for the system `ssh`. It answers only the password prompt of the saved host, or the passphrase prompt of the chosen key. Host fingerprints, one-time codes and jump host passwords are left for you to answer in the terminal. A wrong saved password is tried once, so you don't get locked out.

## Build

You need Xcode 26 or later.

```bash
git clone https://github.com/dodio12138/SSHDock.git
cd SSHDock
open SSHDock.xcodeproj
```

`scripts/package.sh` builds the DMG into `release/`.

## License

[MIT](LICENSE)
