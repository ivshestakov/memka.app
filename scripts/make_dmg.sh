#!/bin/bash
# Собирает dist/Memka-<версия>.dmg из подписанного dist/Memka.app: слева приложение, справа «Программы».
set -euo pipefail
cd "$(dirname "$0")/.."
APP="dist/Memka.app"; VOL="Memka"; DMG="dist/Memka-$(cat VERSION).dmg"
[[ -d "$APP" ]] || { echo "✗ нет $APP"; exit 1; }

STAGE="$(mktemp -d)"
ditto "$APP" "$STAGE/Memka.app"
ln -s /Applications "$STAGE/Applications"
mkdir "$STAGE/.background"
swift scripts/dmg_background.swift "$STAGE/.background/background.png" >/dev/null
sips -s dpiWidth 144 -s dpiHeight 144 "$STAGE/.background/background.png" >/dev/null

RW="$(mktemp -u).dmg"
hdiutil create -srcfolder "$STAGE" -volname "$VOL" -fs HFS+ -format UDRW -ov "$RW" >/dev/null
hdiutil detach "/Volumes/$VOL" 2>/dev/null || true
DEV="$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | grep -E '^/dev/' | head -1 | awk '{print $1}')"
sleep 2
# Раскладка окна требует разрешения «Автоматизация → Finder»; без него DMG соберётся без стиля.
osascript <<EOF || echo "⚠ окно DMG без оформления: нет доступа к Finder"
with timeout of 30 seconds
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 540}
    set vo to the icon view options of container window
    set arrangement of vo to not arranged
    set icon size of vo to 112
    set background picture of vo to file ".background:background.png"
    set position of item "Memka.app" of container window to {165, 205}
    set position of item "Applications" of container window to {495, 205}
    update without registering applications
    delay 1
    close
  end tell
end tell
end timeout
EOF
sync; sleep 1
hdiutil detach "$DEV" >/dev/null || hdiutil detach "$DEV" -force >/dev/null
rm -f "$DMG"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
rm -f "$RW"; rm -rf "$STAGE"
echo "✓ $DMG"
