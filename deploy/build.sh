#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="$(xcrun --show-sdk-path)"
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
flags=(-sdk "$sdk" -target "$(uname -m)-apple-macos14.0")
mkdir -p .build
if [[ "${1:-}" == --shortcuts || "${1:-}" == --trash ]]; then
    # 通过启动服务运行独立应用，保证测试窗口能真正获得键盘焦点。
    name=ShortcutCheck
    source=shortcut_check
    if [[ "$1" == --trash ]]; then name=TrashCheck; source=trash; fi
    app="$PWD/.build/$name.app"
    mkdir -p "$app/Contents/MacOS"
    swiftc "${flags[@]}" src/*.swift "tests/$source.swift" -o "$app/Contents/MacOS/$name"
    sed "s/local.personal.Workbench/local.edwin.${1#--}/;s/@VERSION@/$(cat VERSION)/g;s/EDWIN/$name/g" deploy/Info.plist > "$app/Contents/Info.plist"
    codesign --force --sign - "$app"
    result="$PWD/.build/${1#--}.log"
    : > "$result"
    open -n -W --stdout "$result" --stderr "$result" "$app"
    tail -n 40 "$result"
    grep -qx ".*自测完成" "$result"
    exit
fi
if [[ "${1:-}" == --controls || "${1:-}" == --board || "${1:-}" == --subtask || "${1:-}" == --groups || "${1:-}" == --pins || "${1:-}" == --layout || "${1:-}" == --scroll || "${1:-}" == --project ]]; then
    scope="${1#--}"
    source="$scope"
    if [[ "$scope" == controls || "$scope" == board || "$scope" == subtask || "$scope" == layout || "$scope" == scroll || "$scope" == project ]]; then source=groups; fi
    swiftc "${flags[@]}" src/*.swift "tests/$source.swift" -o ".build/check-$scope"
    ".build/check-$scope" "$1"
    exit
fi
if [[ "${1:-}" == --interface ]]; then
    swiftc "${flags[@]}" src/*.swift tests/interface.swift -o .build/interface
    .build/interface
    exit
fi
app="dist/EDWIN.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
version=$(cat VERSION)
swiftc "${flags[@]}" -O src/*.swift deploy/application.swift -o "$app/MacOS/EDWIN"
sed "s/@VERSION@/$version/g" deploy/Info.plist > "$app/Info.plist"
cp docs/project/version_history.md "$app/Resources/version_history.md"
swift deploy/icon.swift
iconutil -c icns .build/EDWIN.iconset -o "$app/Resources/EDWIN.icns"
plutil -lint "$app/Info.plist"
codesign --force --sign - dist/EDWIN.app
codesign --verify --strict dist/EDWIN.app
