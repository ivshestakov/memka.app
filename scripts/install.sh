#!/bin/bash
# Ставит dist/Memka.app в «Программы» и запускает. Данные и настройки не трогает.
set -euo pipefail
cd "$(dirname "$0")/.."
NEW="dist/Memka.app"; TARGET="/Applications/Memka.app"; LOG="$HOME/Library/Logs/Memka.log"
codesign --verify --deep --strict "$NEW"

# Только копия из «Программ»: рядом может работать Memka в симуляторе iPhone или проверочная.
running() { pgrep -f "^$TARGET/Contents/MacOS/Memka\$"; }
PID="$(running || true)"
if [[ -n "$PID" ]]; then
    # Открытое окошко или несохранённый черновик — не закрываем: текст пропал бы.
    MODE="$(grep -E 'capture: [a-zA-Z]+ → ' "$LOG" | tail -1 || true)"
    DRAFT="$(grep 'capture: closed, draft' "$LOG" | tail -1 || true)"
    if [[ -n "$MODE" && "$MODE" != *"→ idle" ]]; then echo "✗ окошко открыто — закройте и повторите"; exit 1; fi
    if [[ "$DRAFT" == *"draft len"* && "${FORCE:-0}" != 1 ]]; then echo "✗ есть несохранённый черновик (FORCE=1 — всё равно)"; exit 1; fi
    kill "$PID"
    for _ in 1 2 3 4 5 6 7 8 9 10; do running >/dev/null || break; sleep 0.3; done
fi
[[ -e "$TARGET" ]] && trash "$TARGET"
ditto "$NEW" "$TARGET"
rm -rf "$NEW"   # вторая копия с тем же id рядом сбивала бы Spotlight и автозапуск
open "$TARGET"
echo "✓ $TARGET $(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$TARGET/Contents/Info.plist")"
