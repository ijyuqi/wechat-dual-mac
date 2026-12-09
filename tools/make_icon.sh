#!/bin/bash
# Regenerate the project's own icon (no WeChat artwork involved).
# Requires the Swift toolchain / Command Line Tools.

set -euo pipefail
cd "$(dirname "$0")/.."

SDK="${SDK:-$(xcrun --show-sdk-path)}"
mkdir -p build/icon build/tmp build/swift-module-cache build/clang-module-cache

TMPDIR="$PWD/build/tmp" xcrun swiftc \
    -sdk "$SDK" \
    -module-cache-path "$PWD/build/swift-module-cache" \
    -Xcc -fmodules-cache-path="$PWD/build/clang-module-cache" \
    -swift-version 5 -framework AppKit \
    tools/make_clone_icon.swift -o build/make_icon

./build/make_icon build/icon/clone-1024.png
cp build/icon/clone-1024.png docs/icon.png

mkdir -p build/icon/clone.iconset
for spec in '16 icon_16x16' '32 icon_16x16@2x' '32 icon_32x32' '64 icon_32x32@2x' \
            '128 icon_128x128' '256 icon_128x128@2x' '256 icon_256x256' \
            '512 icon_256x256@2x' '512 icon_512x512' '1024 icon_512x512@2x'; do
    set -- $spec
    size="$1"
    name="$2"
    if [ "$size" = "1024" ]; then
        cp build/icon/clone-1024.png "build/icon/clone.iconset/$name.png"
    else
        sips -z "$size" "$size" build/icon/clone-1024.png --out "build/icon/clone.iconset/$name.png" >/dev/null
    fi
done

iconutil -c icns build/icon/clone.iconset -o Resources/CloneIcon.icns
echo "已生成自绘图标：Resources/CloneIcon.icns"
echo "预览：docs/icon.png"
