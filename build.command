#!/bin/zsh
# Build a standalone app without installing it or launching a new process.
set -euo pipefail
cd -- "${0:A:h}"

# Only an unset identity selects ad hoc signing. Never silently downgrade.
sign_identity=-
sign_options=(--timestamp=none)
nested_options=(--timestamp=none --preserve-metadata=identifier,entitlements,flags,runtime)
if (( ${+KUMO_SIGN_IDENTITY} )); then
    sign_identity="$KUMO_SIGN_IDENTITY"
    if [[ -z "${sign_identity//[[:space:]]/}" || "$sign_identity" == "-" ]]; then
        print -u2 "请指定有效的 KUMO_SIGN_IDENTITY，或取消设置该变量以使用临时签名。"
        exit 1
    fi
fi
if [[ "${1:-}" == "--distribution" ]]; then
    if [[ "$sign_identity" == "-" ]]; then
        print -u2 "正式更新需要指定 KUMO_SIGN_IDENTITY。临时签名会让新版 Kumo 失去原有的授权身份。"
        exit 1
    fi
    /bin/zsh Design/verify-release-signing.zsh --preflight
    sign_options=(--timestamp --options runtime)
    nested_options=("${sign_options[@]}" --preserve-metadata=identifier,entitlements)
fi

target="$PWD/Kumo.app"
plist="$PWD/Design/Info.plist"
bundle_id="$(/usr/bin/plutil -extract CFBundleIdentifier raw "$plist")"
if [[ "${1:-}" == "--preview" ]]; then
    target="$PWD/KumoEditPreview.app"
    bundle_id="local.kumo.KumoEditPreview"
fi
if [[ -L "$target" || ( -e "$target" && "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null || true)" != "$bundle_id" ) ]]; then
    print -u2 "无法替换 $target。请先移走重名的文件或符号链接。"
    exit 1
fi

# Some SwiftPM builds stamp the deployment target as the linked SDK, which
# makes AppKit choose legacy controls. Keep the actual SDK and minimum distinct.
sdk_version="$(/usr/bin/xcrun --sdk macosx --show-sdk-version)"
minimum="$(/usr/bin/plutil -extract LSMinimumSystemVersion raw "$plist")"
/usr/bin/swift build -c release -Xlinker -platform_version -Xlinker macos \
    -Xlinker "$minimum" -Xlinker "$sdk_version" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks
stage="$(/usr/bin/mktemp -d "$PWD/.build/package.XXXXXXXX")"
trap '/bin/rm -rf -- "$stage"' EXIT
app="$stage/Kumo.app"
/bin/mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/usr/bin/install -m 755 .build/release/Kumo "$app/Contents/MacOS/Kumo"
# Swift's linker records the absolute source & object paths in the debug map.
# Strip the staged binary only, before signing the complete application.
binary="$app/Contents/MacOS/Kumo"
if /usr/bin/codesign -d "$binary" 2>/dev/null; then
    /usr/bin/codesign --remove-signature "$binary"
fi
/usr/bin/strip -S "$binary"
# Use the bundled updater even when the build machine has SwiftPM artifacts.
while IFS= read -r rpath; do
    case "$rpath" in
        @executable_path/../Frameworks|/usr/lib/swift) ;;
        *) /usr/bin/install_name_tool -delete_rpath "$rpath" "$binary" ;;
    esac
done < <(/usr/bin/otool -l "$binary" | /usr/bin/awk '/cmd LC_RPATH/{getline;getline;sub(/^ *path /,"");sub(/ \(offset .*/,"");print}')
framework="$app/Contents/Frameworks/Sparkle.framework"
/usr/bin/ditto .build/release/Sparkle.framework "$framework"
if [[ "$sign_identity" != "-" ]]; then
    version="$framework/Versions/Current"
    for item in "$version"/XPCServices/*.xpc "$version"/Autoupdate "$version"/Updater.app "$framework"; do
        /usr/bin/codesign --force --sign "$sign_identity" "${nested_options[@]}" "$item"
    done
fi
/usr/bin/codesign --verify --strict --deep "$framework"
/usr/bin/install -m 644 "$plist" "$app/Contents/Info.plist"
if [[ "${1:-}" == "--preview" ]]; then
    /usr/bin/plutil -replace CFBundleIdentifier -string "$bundle_id" "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleName -string KumoEditPreview "$app/Contents/Info.plist"
    /usr/bin/plutil -replace CFBundleDisplayName -string KumoEditPreview "$app/Contents/Info.plist"
fi
# Only ship model definitions and the fallback mesh. Local preferences and
# development files do not belong in the release, even if placed beside a model.
mice="$app/Contents/Resources/Mice"
/bin/mkdir -p "$mice"
/usr/bin/install -m 644 Sources/Kumo/Mice/generic.mesh.json Sources/Kumo/Mice/*.kumo.json(.) "$mice/"
sounds="$app/Contents/Resources/KeySounds"
/bin/mkdir -p "$sounds"
/usr/bin/install -m 644 Sources/Kumo/KeySounds/{red.plist,brown.plist,Notice.txt} "$sounds/"
/bin/cp -R Design/Licenses Design/zh-Hans.lproj "$app/Contents/Resources/"
/usr/bin/swift -O Design/Icon.swift "$stage/Kumo.iconset"
/usr/bin/iconutil -c icns -o "$app/Contents/Resources/Kumo.icns" "$stage/Kumo.iconset"
/usr/bin/codesign --sign "$sign_identity" "${sign_options[@]}" "$app"
/usr/bin/codesign --verify --deep --strict "$app"
if [[ "${1:-}" == "--distribution" ]]; then
    /bin/zsh Design/verify-release-signing.zsh "$app"
fi

# Keep the existing bundle and its file identity for identical rebuilds.
if [[ -x "$target/Contents/MacOS/Kumo" ]] && /usr/bin/diff --no-dereference -qr "$app" "$target" >/dev/null &&
    /usr/bin/codesign --verify --deep --strict "$target"; then
    print "构建内容未变，保留 $target"
    exit 0
fi

# Stage everything first. An unsuccessful build leaves the previous app intact.
/usr/bin/swift - "$app" "$target" <<'SWIFT'
import Foundation
let source = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let manager = FileManager.default
if manager.fileExists(atPath: destination.path) {
    _ = try manager.replaceItemAt(destination, withItemAt: source)
} else {
    try manager.moveItem(at: source, to: destination)
}
SWIFT
print "已生成 $target"
