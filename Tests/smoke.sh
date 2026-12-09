#!/bin/bash
# Smoke tests. By default only cheap checks are run.
# SMOKE_FULL=1 additionally builds and verifies a real clone (takes 1–2 minutes).

set -euo pipefail
cd "$(dirname "$0")/.."

CLI="build/wechat-dual"
if [ ! -x "$CLI" ]; then
    make build-cli
fi

BASE="$PWD/build/smoke-home"
rm -rf "$BASE"
mkdir -p "$BASE"

export WECHAT_DUAL_HOME="$BASE"
export WECHAT_DUAL_STATE_DIR="$BASE/Library/Application Support/微信双开助手"
export WECHAT_DUAL_LOG_DIR="$BASE/Library/Logs/微信双开助手"

echo "== status =="
"$CLI" status | tee "$BASE/status.txt"
grep -q "App Store" "$BASE/status.txt"
grep -q "源微信" "$BASE/status.txt"

echo "== doctor =="
"$CLI" doctor | tee "$BASE/doctor.txt"
grep -q "源签名: 通过" "$BASE/doctor.txt"
grep -q "SIP:" "$BASE/doctor.txt"

echo "== help =="
"$CLI" help >/dev/null

echo "== foreign destination refusal =="
FOREIGN="$BASE/Applications/Foreign.app"
mkdir -p "$FOREIGN/Contents"
cat > "$FOREIGN/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.example.foreign</string>
<key>CFBundleName</key><string>Foreign</string>
</dict></plist>
PLIST
if "$CLI" build --to "$FOREIGN" >"$BASE/foreign.log" 2>&1; then
    echo "错误：应该拒绝覆盖其他 App" >&2
    exit 1
fi
grep -q "目标位置已存在" "$BASE/foreign.log"
test -f "$FOREIGN/Contents/Info.plist"
echo "foreign refusal OK"

if [ "${SMOKE_FULL:-0}" = "1" ]; then
    echo "== full clone build =="
    SOURCE_HASH_BEFORE=$(shasum -a 256 /Applications/WeChat.app/Contents/Info.plist | awk '{print $1}')
    DEST="$BASE/Applications/微信双开.app"
    "$CLI" build --to "$DEST" --bundle-id "com.tencent.xinWeChat.dual.smoke" | tee "$BASE/build.log"

    echo "== verify clone =="
    codesign --verify --deep --strict "$DEST"
    SIGNED_ID=$(codesign -dv "$DEST" 2>&1 | awk -F= '/^Identifier=/{print $2; exit}')
    test "$SIGNED_ID" = "com.tencent.xinWeChat.dual.smoke"
    BUNDLE_ID=$(plutil -extract CFBundleIdentifier raw "$DEST/Contents/Info.plist")
    test "$BUNDLE_ID" = "com.tencent.xinWeChat.dual.smoke"

    ENT=$(codesign -d --entitlements - --xml "$DEST" 2>/dev/null)
    if printf '%s' "$ENT" | grep -q "com.apple.security.app-sandbox"; then
        echo "错误：副本仍带沙盒权限" >&2
        exit 1
    fi
    if ! printf '%s' "$ENT" | grep -q "com.apple.security.cs.disable-library-validation"; then
        echo "错误：缺少 library validation 注入权限" >&2
        exit 1
    fi
    if plutil -extract CFBundleIconName raw "$DEST/Contents/Info.plist" >/dev/null 2>&1; then
        echo "错误：副本仍保留 CFBundleIconName，资产目录图标会覆盖 AppIcon.icns" >&2
        exit 1
    fi

    ICON_ORIG=$(shasum -a 256 /Applications/WeChat.app/Contents/Resources/AppIcon.icns | awk '{print $1}')
    ICON_CLONE=$(shasum -a 256 "$DEST/Contents/Resources/AppIcon.icns" | awk '{print $1}')
    test "$ICON_ORIG" != "$ICON_CLONE"

    SOURCE_HASH_AFTER=$(shasum -a 256 /Applications/WeChat.app/Contents/Info.plist | awk '{print $1}')
    test "$SOURCE_HASH_BEFORE" = "$SOURCE_HASH_AFTER"
    codesign --verify --deep --strict /Applications/WeChat.app

    echo "full clone OK: $DEST"
fi

echo "PASS"
