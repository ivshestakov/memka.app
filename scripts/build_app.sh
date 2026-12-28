#!/bin/bash
# Проверочная сборка dist-test/Memka.app (debug, свой bundle id) — для --selftest.
# Приложение для себя собирает scripts/release.sh, ставит scripts/install.sh.
#   APP, BUNDLE_ID, TIMESTAMP, FEED_URL — для release.sh. Версия — из VERSION.
#   Без FEED_URL сборка не обновляется и в сеть за обновлениями не ходит.
#   PROFILE — файл профиля Developer ID с правом на iCloud. Без него сборка без общего списка.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
VERSION="${VERSION:-$(cat VERSION)}"
swift build -c "$CONFIG" --product Memka
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Memka"

APP="${APP:-dist-test/Memka.app}"
# Свой id у проверочной: с общим автозапуск мог бы открыть её вместо настоящей.
BUNDLE_ID="${BUNDLE_ID:-com.ivshestakov.memoryapp.test}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp "$BIN" "$APP/Contents/MacOS/Memka"
mkdir -p "$APP/Contents/Frameworks"
ditto .build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Memka" 2>/dev/null

# Открытый ключ panic-kit; закрытым подписывает scripts/release.sh.
UPDATES=""
if [[ -n "${FEED_URL:-}" ]]; then
    UPDATES="<key>SUFeedURL</key><string>${FEED_URL}</string>
    <key>SUPublicEDKey</key><string>jxJctZXd7IIRthQEe2DyTHYZvNZ4gVv0/kbh4C94pgo=</string>
    <key>SUEnableAutomaticChecks</key><true/>
    <key>SUScheduledCheckInterval</key><integer>86400</integer>
    <key>SUVerifyUpdateBeforeExtraction</key><true/>"
fi

# Файл переноса .memka открывается двойным щелчком — только у выпускной сборки:
# объяви его и проверочная копия, Finder мог бы открыть файл ею.
DOCS=""
if [[ "$BUNDLE_ID" == "com.ivshestakov.memoryapp" ]]; then
    DOCS="<key>UTExportedTypeDeclarations</key><array><dict>
        <key>UTTypeIdentifier</key><string>com.ivshestakov.memka.transfer</string>
        <key>UTTypeDescription</key><string>Memka export</string>
        <key>UTTypeConformsTo</key><array><string>public.json</string></array>
        <key>UTTypeIconFile</key><string>AppIcon</string>
        <key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>memka</string></array></dict>
    </dict></array>
    <key>CFBundleDocumentTypes</key><array><dict>
        <key>CFBundleTypeName</key><string>Memka export</string>
        <key>CFBundleTypeRole</key><string>Viewer</string>
        <key>LSHandlerRank</key><string>Owner</string>
        <key>LSItemContentTypes</key><array><string>com.ivshestakov.memka.transfer</string></array>
    </dict></array>"
fi

# Право на iCloud даёт профиль внутри приложения; CloudKit без этого права завершил бы программу,
# поэтому контейнер в Info.plist пишем только вместе с профилем.
CLOUD=""
RIGHTS=()
if [[ -n "${PROFILE:-}" ]]; then
    CONTAINER="iCloud.com.panic-kit.memka"
    TEAM="975ZZPJQNB"
    ENTITLEMENTS="$(mktemp -d)/Memka.entitlements"
    cat > "$ENTITLEMENTS" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>com.apple.application-identifier</key><string>${TEAM}.${BUNDLE_ID}</string>
    <key>com.apple.developer.team-identifier</key><string>${TEAM}</string>
    <key>com.apple.developer.aps-environment</key><string>production</string>
    <key>com.apple.developer.icloud-container-environment</key><string>Production</string>
    <key>com.apple.developer.icloud-services</key><array><string>CloudKit</string></array>
    <key>com.apple.developer.icloud-container-identifiers</key><array><string>${CONTAINER}</string></array>
</dict></plist>
ENT
    cp "$PROFILE" "$APP/Contents/embedded.provisionprofile"
    CLOUD="<key>MemkaCloudContainer</key><string>${CONTAINER}</string>"
    RIGHTS=(--entitlements "$ENTITLEMENTS")
fi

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
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleLocalizations</key><array><string>en</string><string>uk</string><string>ru</string><string>it</string><string>es</string><string>pt-PT</string><string>de</string><string>fr</string></array>
    ${UPDATES}
    ${DOCS}
    ${CLOUD}
    ${PLIST_EXTRA:-}
    <key>NSHumanReadableCopyright</key><string>Ivan Shestakov</string>
</dict>
</plist>
PLIST

# Стабильная подпись Developer ID — macOS не переспрашивает «Мониторинг ввода» после пересборки.
IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
sign() { codesign --force "${TIMESTAMP:---timestamp=none}" --options runtime --sign "$IDENTITY" "$@"; }
if [[ -n "$IDENTITY" ]]; then
    # Изнутри наружу: сначала вложенное в Sparkle, потом само приложение.
    SP="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
    for x in "$SP"/XPCServices/*.xpc "$SP/Autoupdate" "$SP/Updater.app" "$APP/Contents/Frameworks/Sparkle.framework"; do sign "$x"; done
    sign ${RIGHTS[@]+"${RIGHTS[@]}"} "$APP"
else
    echo "warning: Developer ID не найден — подпись ad-hoc, разрешения придётся выдавать после каждой сборки" >&2
    codesign --force --deep --sign - "$APP"
fi
echo "Built $APP ($VERSION, $CONFIG)"
