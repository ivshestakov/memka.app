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
echo "✓ Memka $(cat VERSION)"
