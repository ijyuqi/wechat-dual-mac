#!/bin/bash
# Build Resources/CloneIcon.icns from your own square PNG.
# Usage: ./tools/icon_from_png.sh /path/to/icon.png
#        make icon-from-png PNG=/path/to/icon.png

set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$#" -ne 1 ]; then
    echo "用法: $0 /path/to/icon.png（建议 1024x1024、正方形、透明背景）" >&2
    exit 1
fi
SRC="$1"
if [ ! -f "$SRC" ]; then
    echo "找不到图片：$SRC" >&2
    exit 1
fi

WIDTH=$(sips -g pixelWidth "$SRC" 2>/dev/null | awk '/pixelWidth/ {print $2; exit}')
HEIGHT=$(sips -g pixelHeight "$SRC" 2>/dev/null | awk '/pixelHeight/ {print $2; exit}')
if [ -z "$WIDTH" ] || [ -z "$HEIGHT" ]; then
    echo "无法读取图片尺寸：$SRC" >&2
    exit 1
fi
if [ "$WIDTH" != "$HEIGHT" ]; then
    echo "图标必须是正方形（当前 ${WIDTH}x${HEIGHT}）" >&2
    exit 1
fi

mkdir -p build/icon build/tmp
sips -s format png -z 1024 1024 "$SRC" --out build/icon/custom-1024.png >/dev/null

rm -rf build/icon/custom.iconset
mkdir -p build/icon/custom.iconset
for spec in '16 icon_16x16' '32 icon_16x16@2x' '32 icon_32x32' '64 icon_32x32@2x' \
            '128 icon_128x128' '256 icon_128x128@2x' '256 icon_256x256' \
            '512 icon_256x256@2x' '512 icon_512x512' '1024 icon_512x512@2x'; do
    set -- $spec
    size="$1"
    name="$2"
    if [ "$size" = "1024" ]; then
        cp build/icon/custom-1024.png "build/icon/custom.iconset/$name.png"
    else
        sips -z "$size" "$size" build/icon/custom-1024.png --out "build/icon/custom.iconset/$name.png" >/dev/null
    fi
done

iconutil -c icns build/icon/custom.iconset -o Resources/CloneIcon.icns
cp build/icon/custom-1024.png docs/icon.png

echo "已生成 Resources/CloneIcon.icns 和 docs/icon.png"
echo "下一步："
echo "  make install"
echo "  然后在控制器里退出双开微信并点“重建副本”"
echo "  或：./build/wechat-dual quit && ./build/wechat-dual build --launch"
