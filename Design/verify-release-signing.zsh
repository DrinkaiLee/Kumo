#!/bin/zsh
# Release identity and Sparkle's archive signature protect different things.
# Check the real signature, not just the signer's display name or Info.plist.
set -euo pipefail
fail() { print -u2 -- "$1"; exit 1; }

team_file="${0:A:h}/ReleaseTeamID.txt"
[[ -f "$team_file" ]] || fail "请先将 Kumo 正式发布所用的 Apple Team ID 写入 Design/ReleaseTeamID.txt。"
team="$(<"$team_file")"
[[ "$team" =~ '^[A-Z0-9]{10}$' ]] || fail "发布团队编号应为 10 位大写字母或数字。"
if [[ "${1:-}" == --preflight ]]; then
    # Use an exact certificate fingerprint. The team pin survives renewal.
    hash="${KUMO_SIGN_IDENTITY:-}"
    [[ "$hash" =~ '^[A-Fa-f0-9]{40}$' ]] || fail "请用 Developer ID Application 证书的 SHA-1 指纹指定 KUMO_SIGN_IDENTITY。"
    identities="$(/usr/bin/security find-identity -v -p codesigning)"
    /usr/bin/awk -v hash="${(U)hash}" -v team="$team" '
        $2 == hash && /"Developer ID Application: / && index($0, "(" team ")\"") { ok=1 }
        END { exit !ok }
    ' <<< "$identities" || fail "未找到指定发布团队的有效 Developer ID Application 签名身份。"
    exit 0
fi

app="${1:?请传入 Kumo.app 的路径}"
# Apple TN3127, Developer ID Application. Match the team across certificate renewals.
requirement='identifier "local.mouseatlas.MouseAtlas" and anchor apple generic'
requirement+=' and certificate 1[field.1.2.840.113635.100.6.2.6] exists'
requirement+=' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
requirement+=" and certificate leaf[subject.OU] = \"$team\""
/usr/bin/codesign --verify --strict --deep --test-requirement "=$requirement" "$app" ||
    fail "Kumo 的正式签名、应用标识或发布团队不匹配，已停止打包。"
