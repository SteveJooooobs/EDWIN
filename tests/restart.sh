#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
root=$(mktemp -d "$PWD/.build/restart.XXXXXX")
trap 'rm -rf "$root"' EXIT
app="$root/更新自测.app"
mkdir -p "$app/Contents/MacOS"
sdk="$(xcrun --show-sdk-path)"
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
swiftc -sdk "$sdk" -target "$(uname -m)-apple-macos14.0" src/*.swift tests/restart.swift -o "$app/Contents/MacOS/RestartCheck"
id="local.edwin.restart.$(uuidgen)"
sed "s/local.personal.Workbench/$id/;s/@VERSION@/0.2.8/g;s/EDWIN/RestartCheck/g" deploy/Info.plist > "$app/Contents/Info.plist"
ditto "$app" "$root/新版.app"
plutil -replace CFBundleShortVersionString -string 0.2.9 "$root/新版.app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --force --sign - "$root/新版.app"
"$app/Contents/MacOS/RestartCheck" &
old=$!
wait "$old"
for _ in {1..80}; do
    if [[ -s "$root/started" ]]; then
        [[ $(cat "$root/started") != "$old" ]]
        echo "通过 自动检查默认关闭、开关保存、弹窗关闭、旧版退出、新版自主启动"
        exit 0
    fi
    sleep 0.1
done
echo "新版未能自主启动" >&2
exit 1
