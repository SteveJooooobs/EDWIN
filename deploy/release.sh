#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(cat VERSION)
tag="v$version"
repo=SteveJooooobs/EDWIN
export PATH="$PWD/.build/gh-cli:$PATH"

fail() { echo "$1" >&2; exit 1; }
[[ $(git branch --show-current) == main ]] || fail "请在 main 发布。"
[[ $(git remote get-url --push origin) == "https://github.com/$repo.git" ]] || fail "请核对 EDWIN 的远端仓库。"
[[ $(git show "$tag:VERSION") == "$version" ]] || fail "请核对本地标签 $tag 和 VERSION。"
git merge-base --is-ancestor "$tag" HEAD || fail "版本标签尚未合入 main。"
git diff --quiet "$tag" -- VERSION src deploy/{application.swift,build.sh,icon.swift,sign.swift,Info.plist} docs/project/version_history.md ||
    fail "应用源码或更新记录与 $tag 不一致。"

work=$(mktemp -d)
mounted=false
cleanup() {
    if $mounted; then hdiutil detach "$work/mount" -quiet || return; fi
    rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/source" "$work/image" "$work/mount" dist

# 从标签重新构建，安装盘只包含应用和“应用程序”快捷方式。
git archive "$tag" | tar -x -C "$work/source"
bash "$work/source/deploy/build.sh"
app="$work/source/dist/EDWIN.app"
plist="$app/Contents/Info.plist"
[[ $(plutil -extract CFBundleShortVersionString raw "$plist") == "$version" ]] || fail "应用版本与标签不符。"
arch=$(lipo -archs "$app/Contents/MacOS/EDWIN")
case "$arch" in
    arm64) chip="Apple 芯片" ;;
    x86_64) chip="Intel 处理器" ;;
    *) fail "未识别的处理器架构 $arch" ;;
esac
minimum=$(plutil -extract LSMinimumSystemVersion raw "$plist")
name="EDWIN-$version-macOS-$arch.dmg"
ditto --noextattr "$app" "$work/image/EDWIN.app"
ln -s /Applications "$work/image/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname EDWIN -srcfolder "$work/image" "$work/$name"
hdiutil verify -quiet "$work/$name"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$work/mount" "$work/$name"
mounted=true
codesign --verify --strict "$work/mount/EDWIN.app"
cmp "$app/Contents/MacOS/EDWIN" "$work/mount/EDWIN.app/Contents/MacOS/EDWIN"
[[ $(readlink "$work/mount/Applications") == /Applications ]] || fail "安装入口不正确。"
hdiutil detach -quiet "$work/mount"
mounted=false
mv "$work/$name" "dist/$name"
echo "安装包验证通过 · dist/$name"
[[ ${1:-} == --publish ]] || exit 0

awk -v v="$version" '/^## / { if (found) exit; found=($2==v); next } found {print}' \
    "$work/source/docs/project/version_history.md" > "$work/notes.md"
[[ -s "$work/notes.md" ]] || fail "未找到 $version 的更新记录。"
key=$(awk '/static let publicKey =/ {print $5}' "$work/source/src/installer.swift" | tr -d '"')
signature=$(swift "$work/source/deploy/sign.swift" "dist/$name" "$key")
cat >> "$work/notes.md" <<EOF

### Mac 安装
适用于搭载 ${chip}的 Mac，需 macOS $minimum 或更高版本。下载下方的 **$name**，打开磁盘映像，将 EDWIN 拖入 Applications。更新前请先退出正在运行的 EDWIN。

此试用版采用本地临时签名，未经 Apple 公证，首次打开时 macOS 可能会阻止运行。

SHA-256 · \`$(shasum -a 256 "dist/$name" | cut -d ' ' -f1)\`

<!--
EDWIN-Signature $signature
-->
EOF
gh auth status --hostname github.com --active >/dev/null 2>&1 || fail "请先登录 GitHub CLI。"
git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push --atomic origin main "refs/tags/$tag"
gh release create "$tag" "dist/$name" --repo "$repo" --verify-tag --title "EDWIN $version" --notes-file "$work/notes.md"
gh release download "$tag" --repo "$repo" --pattern "$name" --dir "$work/download"
cmp "dist/$name" "$work/download/$name"
echo "$tag 已发布，下载文件与本地安装包一致。"
