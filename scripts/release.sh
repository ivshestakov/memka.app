#!/bin/bash
# Выпуск: тесты → release-сборка → подпись Developer ID → нотаризация → DMG (тоже подписан и нотаризован).
# Итог: dist/Memka.app и dist/Memka-<версия>.dmg. Поставить себе: scripts/install.sh
#
# Свои данные — в scripts/release.env (в git не попадает):
#   NOTARY_KEY=путь к AuthKey_….p8   NOTARY_KEY_ID=…   NOTARY_ISSUER=…
# Без нотаризации: SKIP_NOTARIZE=1 scripts/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f scripts/release.env ]] && source scripts/release.env
export APP="dist/Memka.app" BUNDLE_ID="com.ivshestakov.memoryapp" TIMESTAMP="--timestamp"
export FEED_URL="https://panic-kit.com/memka/appcast.xml"
# Профиль с правом на iCloud: скачать — python3 ~/Documents/CLAUDE/_shared/asc_signing.py install "Memka Mac Developer ID".
# Без него не выпускаем: обновление молча лишило бы людей общего списка. Своя сборка без iCloud — NO_CLOUD=1.
if [[ "${NO_CLOUD:-0}" != 1 ]]; then
    for p in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"/*; do
        NAME="$(security cms -D -i "$p" 2>/dev/null | plutil -extract Name raw - 2>/dev/null || true)"
        if [[ "$NAME" == "Memka Mac Developer ID" ]]; then export PROFILE="$p"; fi
    done
    [[ -n "${PROFILE:-}" ]] || { echo "✗ нет профиля «Memka Mac Developer ID»"; exit 1; }
fi
IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"

notarize() {
    local result
    result="$(xcrun notarytool submit "$1" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait 2>&1 | tee /dev/stderr)"
    grep -q "status: Accepted" <<<"$result" || { echo "✗ нотаризация не пройдена: $1"; exit 1; }
}

swift test
for attempt in 1 2 3; do   # сервер меток времени Apple иногда не отвечает с первого раза
    scripts/build_app.sh release && break
    [[ $attempt == 3 ]] && exit 1
    sleep 5
done
codesign --verify --deep --strict "$APP"
SIGNATURE="$(codesign -dvv "$APP" 2>&1)"
[[ "$SIGNATURE" == *"Authority=Developer ID Application"* && "$SIGNATURE" == *"Timestamp="* ]] || { echo "✗ нет подписи Developer ID с меткой времени"; exit 1; }

if [[ -n "${PROFILE:-}" ]]; then
    ENTS="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)"
    [[ "$ENTS" == *"iCloud.com.panic-kit.memka"* && -f "$APP/Contents/embedded.provisionprofile" ]] || { echo "✗ в подписи нет права на iCloud"; exit 1; }
fi

if [[ "${SKIP_NOTARIZE:-0}" != 1 ]]; then
    ditto -c -k --keepParent "$APP" dist/notarize.zip
    notarize dist/notarize.zip
    rm -f dist/notarize.zip
    xcrun stapler staple "$APP"
fi

scripts/make_dmg.sh
DMG="dist/Memka-$(cat VERSION).dmg"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
if [[ "${SKIP_NOTARIZE:-0}" != 1 ]]; then
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    spctl -a -vv "$APP"
    spctl -a -vv -t open --context context:primary-signature "$DMG"
fi
shasum -a 256 "$DMG"

# Запись для ленты обновлений: без подписи EdDSA установленные копии обновление отвергнут.
ED="$(.build/artifacts/sparkle/Sparkle/bin/sign_update "$DMG")" || { echo "✗ sign_update не подписал"; exit 1; }
[[ "$ED" == *edSignature=* ]] || { echo "✗ неожиданный ответ sign_update"; exit 1; }
V="$(cat VERSION)"
cat > dist/appcast-item.xml <<ITEM
    <item>
      <title>Memka $V</title>
      <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
      <sparkle:version>$V</sparkle:version>
      <sparkle:shortVersionString>$V</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description><![CDATA[ ЧТО НОВОГО ]]></description>
      <enclosure
        url="https://github.com/ivshestakov/memka.app/releases/download/v$V/Memka-$V.dmg"
        type="application/octet-stream"
        $ED />
    </item>
ITEM
echo "→ dist/appcast-item.xml: вставить в начало ленты и написать, что нового"
echo "✓ Memka $(cat VERSION)"
