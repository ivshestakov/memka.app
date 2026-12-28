# Memka для iPhone

```bash
brew install xcodegen
cd Mobile && xcodegen && open MemkaMobile.xcodeproj
```

- `Shared/` — общее у приложения и виджетов; `iOS/` — приложение; `Widgets/` — кнопка записи, «Сегодня», карточка записи.
- Данные лежат в App Group, чтобы их видели виджеты. Пишет только приложение.
- Debug — без iCloud и без подписи; Release — с iCloud и Push, нужны профили из `project.yml`. Без прав в подписи CloudKit завершает программу.
- `release-ios.sh` собирает, проверяет права и загружает в TestFlight; `NO_UPLOAD=1` — только собрать.

## Проверка голоса в симуляторе

Микрофон симулятора — микрофон Mac, а модель речи в симуляторе может не запускаться. В отладочной сборке:

```bash
SIMCTL_CHILD_MEMKA_VOICE_TEXT="Call Emma tomorrow" xcrun simctl launch booted com.panic-kit.memka
```

и нажать микрофон на виджете: дальше всё как с настоящей речью. `SIMCTL_CHILD_MEMKA_VOICE_FILE=/путь.caf` подаёт звук из файла.
