#!/bin/zsh
# Build local release assets. Publishing to GitHub remains an explicit step.
set -euo pipefail
cd -- "${0:A:h:h}"
./build.command --distribution

plist=Kumo.app/Contents/Info.plist
readBundleField() { /usr/bin/plutil -extract "$1" raw "$plist"; }
version=$(readBundleField CFBundleShortVersionString)
build=$(readBundleField CFBundleVersion)
minimum=$(readBundleField LSMinimumSystemVersion)
bundle=$(readBundleField CFBundleIdentifier)
[[ "$version" =~ '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' &&
   "$build" =~ '^[1-9][0-9]*$' && "$minimum" =~ '^[0-9]+\.[0-9]+(\.[0-9]+)?$' &&
   "$bundle" == local.mouseatlas.MouseAtlas ]] || { print -u2 "请检查正式版的版本号、构建号与应用标识。"; exit 1; }
/usr/bin/lipo -verify_arch arm64 Kumo.app/Contents/MacOS/Kumo
/bin/zsh Design/verify-release-signing.zsh Kumo.app
tools=(.build/artifacts/*/Sparkle/bin(N/))
(( ${#tools} == 1 )) || { print -u2 "请检查 SwiftPM 的 Sparkle 工具目录。"; exit 1; }
bin="$PWD/$tools[1]"
account=DrinkaiLee.Kumo.updates
key=$("$bin/generate_keys" --account "$account" -p)
[[ -n "$key" && "$key" == "$(readBundleField SUPublicEDKey)" ]] || {
    print -u2 "钥匙串中的 Kumo 更新签名密钥与应用公钥不符。"
    exit 1
}

# Keep each prepared release separate, including retries of the same build.
mkdir -p .build/updates
stage=$(mktemp -d "$PWD/.build/updates/v$version-$build.XXXXXXXX")
zip="Kumo-v$version-macOS-arm64.zip"
/usr/bin/ditto -c -k --keepParent --norsrc --noextattr Kumo.app "$stage/$zip"
cd "$stage"
signature=$("$bin/sign_update" --account "$account" -p "$zip")
"$bin/sign_update" --account "$account" --verify "$zip" "$signature"
base="https://github.com/DrinkaiLee/Kumo/releases"
cat > appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Kumo</title>
    <sparkle:bundleIdentifier>$bundle</sparkle:bundleIdentifier>
    <item>
      <title>Kumo $version</title>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$base/tag/v$version</sparkle:fullReleaseNotesLink>
      <enclosure url="$base/download/v$version/$zip" type="application/octet-stream"
        length="$(/usr/bin/stat -f%z "$zip")" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
"$bin/sign_update" --account "$account" appcast.xml
"$bin/sign_update" --account "$account" --verify appcast.xml
/usr/bin/shasum -a 256 "$zip" appcast.xml > SHA256SUMS.txt
print "已生成并验证 v$version 的发布文件，尚未上传。"
print "$stage"
