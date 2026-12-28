#!/bin/bash
# Сборка для TestFlight: архив, подпись, загрузка в App Store Connect.
#   ./release-ios.sh [номер сборки]   — по умолчанию следующий после последней загруженной
#   NO_UPLOAD=1 ./release-ios.sh      — только собрать и проверить подпись
# Профили «Memka iOS App Store» и «Memka Widgets iOS App Store» должны стоять в папке Xcode.
# Номера ключа App Store Connect — в scripts/release.env (в git не попадает).
set -euo pipefail
cd "$(dirname "$0")"
ENV_FILE="${ENV_FILE:-../scripts/release.env}"
[[ -f "$ENV_FILE" ]] || ENV_FILE=../../src/scripts/release.env
source "$ENV_FILE"

LAST=0
[[ -f .last-build ]] && LAST="$(cat .last-build)"
BUILD="${1:-$((LAST + 1))}"
OUT=build
rm -rf "$OUT"
xcodegen generate >/dev/null
xcodebuild archive -project MemkaMobile.xcodeproj -scheme Memka -destination 'generic/platform=iOS' \
    -archivePath "$OUT/Memka.xcarchive" -derivedDataPath "$OUT/dd" CURRENT_PROJECT_VERSION="$BUILD" 2>&1 \
    | grep -E 'error|ARCHIVE' || true
[[ -d "$OUT/Memka.xcarchive" ]] || { echo "архив не собрался" >&2; exit 1; }
rm -rf "$OUT/dd"
xcodebuild -exportArchive -archivePath "$OUT/Memka.xcarchive" -exportOptionsPlist ExportOptions.plist -exportPath "$OUT" 2>&1 \
    | grep -E 'error|EXPORT' || true
IPA="$OUT/Memka.ipa"
[[ -f "$IPA" ]] || { echo "IPA не собрался" >&2; exit 1; }

# Без этих прав CloudKit завершит программу при запуске.
CHECK="$(mktemp -d)"
unzip -q "$IPA" -d "$CHECK"
RIGHTS="$(codesign -d --entitlements - --xml "$CHECK/Payload/Memka.app" 2>/dev/null)"
CONTAINER="$(plutil -extract MemkaCloudContainer raw "$CHECK/Payload/Memka.app/Info.plist")"
rm -rf "$CHECK"
if [[ -z "$CONTAINER" || "$RIGHTS" != *"$CONTAINER"* || "$RIGHTS" != *aps-environment* ]]; then
    echo "в подписи нет прав iCloud или Push" >&2
    exit 1
fi
echo "сборка $BUILD: $(du -h "$IPA" | cut -f1), права iCloud и Push на месте"
[[ -n "${NO_UPLOAD:-}" ]] && exit 0

xcrun altool --upload-app -t ios -f "$IPA" --apiKey "$NOTARY_KEY_ID" --apiIssuer "$NOTARY_ISSUER"
echo "$BUILD" > .last-build
