#!/bin/bash
# Gera o Alexmoney.app com o compilador das Command Line Tools, sem Xcode (macOS 13).
set -euo pipefail
cd "$(dirname "$0")"

CORE=../ios/AlexmoneyCore/Sources/AlexmoneyCore
OUT=build
APP="$OUT/Alexmoney.app"
FLAGS=(-O -swift-version 5 -target "$(uname -m)-apple-macos13.0" -sdk "$(xcrun --show-sdk-path)")

rm -rf "$OUT"
mkdir -p "$OUT/obj" "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "→ Cálculos (os mesmos do iPhone)"
swiftc "${FLAGS[@]}" -parse-as-library -whole-module-optimization -module-name AlexmoneyCore \
    -emit-library -static -o "$OUT/obj/libAlexmoneyCore.a" \
    -emit-module -emit-module-path "$OUT/obj/AlexmoneyCore.swiftmodule" "$CORE"/*.swift

echo "→ Telas do Mac"
swiftc "${FLAGS[@]}" -parse-as-library -module-name Alexmoney -I "$OUT/obj" -L "$OUT/obj" -lAlexmoneyCore \
    Alexmoney/*.swift -o "$APP/Contents/MacOS/Alexmoney"

ICON=../ios/Alexmoney/Assets.xcassets/AppIcon.appiconset/icon.png
SET="$OUT/obj/AppIcon.iconset"
mkdir -p "$SET"
for s in 16 32 128 256 512; do
    sips -z $s $s "$ICON" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s * 2)) $((s * 2)) "$ICON" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"

cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "✓ Pronto: mac/$APP"
