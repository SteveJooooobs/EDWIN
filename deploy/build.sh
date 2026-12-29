#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
sdk="$(xcrun --show-sdk-path)"
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    sdk=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
flags=(-sdk "$sdk" -target "$(uname -m)-apple-macos14.0")
mkdir -p .build
if [[ "${1:-}" == --shortcuts ]]; then
    swiftc "${flags[@]}" src/shortcuts.swift tests/shortcut_check.swift -o .build/check-shortcuts
    .build/check-shortcuts
    exit
fi
if [[ "${1:-}" == --controls || "${1:-}" == --board || "${1:-}" == --subtask || "${1:-}" == --groups || "${1:-}" == --trash || "${1:-}" == --pins || "${1:-}" == --layout || "${1:-}" == --scroll || "${1:-}" == --project ]]; then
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
