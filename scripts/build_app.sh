#!/bin/bash
# Проверочная сборка dist-test/Memka.app (debug, свой bundle id) — для --selftest.
# Приложение для себя собирает scripts/release.sh, ставит scripts/install.sh.
#   APP, BUNDLE_ID, TIMESTAMP — для release.sh. Версия — из VERSION.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
VERSION="$(cat VERSION)"
swift build -c "$CONFIG" --product Memka
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Memka"

APP="${APP:-dist-test/Memka.app}"
# Свой id у проверочной: с общим автозапуск мог бы открыть её вместо настоящей.
BUNDLE_ID="${BUNDLE_ID:-com.ivshestakov.memoryapp.test}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp "$BIN" "$APP/Contents/MacOS/Memka"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleName</key><string>Memka</string>
    <key>CFBundleDisplayName</key><string>Memka</string>
    <key>CFBundleExecutable</key><string>Memka</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>Ivan Shestakov</string>
</dict>
</plist>
PLIST

# Стабильная подпись Developer ID — macOS не переспрашивает «Мониторинг ввода» после пересборки.
IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
if [[ -n "$IDENTITY" ]]; then
    codesign --force "${TIMESTAMP:---timestamp=none}" --options runtime --sign "$IDENTITY" "$APP"
else
    echo "warning: Developer ID не найден — подпись ad-hoc, разрешения придётся выдавать после каждой сборки" >&2
    codesign --force --sign - "$APP"
fi
echo "Built $APP ($VERSION, $CONFIG)"
