#!/bin/bash
# Строи Kazhi.app от SPM binary-то.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> swift build -c release"
swift build -c release

APP="build/Kazhi.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/Kazhi "$APP/Contents/MacOS/Kazhi"
cp scripts/Info.plist "$APP/Contents/Info.plist"

# Икона
if [ ! -f build/Kazhi.icns ]; then
    echo "==> generating icon"
    mkdir -p build/icon.iconset
    swift scripts/make_icon.swift build/icon-1024.png
    for s in 16 32 64 128 256 512; do
        sips -z $s $s build/icon-1024.png --out "build/icon.iconset/icon_${s}x${s}.png" >/dev/null
        d=$((s * 2))
        sips -z $d $d build/icon-1024.png --out "build/icon.iconset/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns build/icon.iconset -o build/Kazhi.icns
fi
cp build/Kazhi.icns "$APP/Contents/Resources/Kazhi.icns"

# Стабилна идентичност: Apple Development сертификат, ако има такъв —
# иначе ad-hoc (внимание: ad-hoc чупи Accessibility правото при всеки rebuild)
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')
if [ -n "$IDENTITY" ]; then
    echo "==> codesign ($IDENTITY)"
    codesign --force --sign "$IDENTITY" "$APP"
else
    echo "==> codesign (ad-hoc)"
    codesign --force --deep -s - "$APP"
fi

echo "==> done: $APP"
