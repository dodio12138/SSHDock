#!/bin/bash
# 打包：构建通用版（Intel 和 Apple 芯片），做成 DMG，放进 release/。
#
#   scripts/package.sh
#
# 默认用匿名签名。个人开发证书的名字里有邮箱，不要用它签发给别人的包。
# 有 Developer ID 证书时可以签名并公证，下载的人就不会被系统拦下：
#   SIGN_IDENTITY="Developer ID Application: …" NOTARY_PROFILE=配置名 scripts/package.sh
set -euo pipefail
cd "$(dirname "$0")/.."

identity="${SIGN_IDENTITY:--}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

echo "构建…"
xcodebuild build -quiet -project SSHDock.xcodeproj -scheme SSHDock -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath build/package \
    CODE_SIGN_IDENTITY="$identity" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO
app="build/package/Build/Products/Release/SSHDock.app"
codesign --verify --deep --strict "$app"

version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")"
dmg="release/SSHDock-$version.dmg"
mkdir -p release "$work/SSHDock"
ditto "$app" "$work/SSHDock/SSHDock.app"
ln -s /Applications "$work/SSHDock/Applications"

echo "制作 DMG…"
hdiutil create -quiet -ov -volname "SSHDock $version" -srcfolder "$work/SSHDock" -fs HFS+ -format UDZO "$dmg"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    echo "公证…"
    codesign --sign "$identity" --timestamp "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
fi
(cd release && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
echo "完成：$dmg"
