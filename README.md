# Memka

A tiny macOS menu-bar app that remembers who needs to hear what.

Press the right ⌘ twice, type or dictate "Call Emma tomorrow because it's her birthday", press Enter.
Memka works out the person, the date and the reason, and puts the note on Emma's checklist.

![Memka: the input panel, people with their notes, and today's list](docs/screenshot.png)

## What it does

- **Capture in seconds.** A small glass panel opens on top of any app, full-screen ones included, and closes when you are done. It is a plain text field, so any dictation app works with it.
- **Understands the note.** Who it is about, when it is due, and why. New people are created as you mention them.
- **Eight languages**, detected automatically: English, Ukrainian, Russian, Italian, Spanish, Portuguese, German, French. The interface speaks the same eight.
- **People first.** Every person has a checklist. Swipe down or press ↓ in the panel to see everyone, plus what is due today or overdue.
- **Fixable.** Click a word in a note to say "this is a person" and the whole list is sorted again. ⌘Z undoes anything.
- **Statuses.** Check a note and say how it ended, or add a short line whenever something moves. Each one keeps its date and time.
- **Shared list, if you want it.** Turn on iCloud in Settings and every device with your Apple ID shows the same list.
- **Comments** with bullets, bold, italic and strikethrough, all from the keyboard.

## Private by default

Notes are one readable JSON file on your Mac, with daily backups. No account, no telemetry.

The shared list is off until you turn it on. Then your notes are also kept in your private iCloud, encrypted, and your devices exchange them through Apple. We have no server and cannot see them.

Once a day Memka asks panic-kit.com whether there is a new version. The request carries nothing about you, your Mac or your notes, and you can turn it off in Settings.

macOS keeps the language data that helps recognise names only while it has room for it. When data for your language is missing, Memka asks macOS to download it from Apple, at most once a week and never over a metered connection. Apple gets a language, not your notes.

There is one more optional exception for notes: you can add your own Claude API key in Settings. Then the text of each *new* note, today's date, and the names and aliases of your people are sent to Anthropic, and Claude Haiku corrects what the built-in rules got wrong. The key is kept in the macOS Keychain. Offline, or without a key, the built-in rules do the work.

## Install

macOS 15 or newer, Apple silicon.

```bash
brew install --cask ivshestakov/tap/memka
```

Or download the DMG from [Releases](https://github.com/ivshestakov/memka.app/releases/latest). The app is signed and notarized by Apple, and updates itself after asking you.

To notice the double ⌘, Memka asks for **Input Monitoring**. It does not read or store what you type. If you would rather not allow it, use ⌃⌥M, or set your own shortcut in Settings.

## Keys

| | |
|---|---|
| Right ⌘ twice, or ⌃⌥M | open the panel |
| Enter · Esc | save · close |
| Tab | pick another person |
| `@name` | say who it is about |
| ↓ or swipe down | show people, notes and today |
| Space · Enter · ⌫ | check · edit · delete |
| ⌘M · ⌘F · ⌘Z | move · search · undo |
| In a comment: `* ` · ⌘B · ⌘I · ⌘⇧X | bullet · bold · italic · strikethrough |

## Moving to another Mac

Settings → **Export to File…** saves everything in one `.memka` file: people, notes, the trash, and your language, shortcut and window look. Open that file on the other Mac and Memka asks before replacing what is there; the previous notes are kept in `backups`. The file is plain text, so treat it like your notes. Your Claude key is not in it.

## Where things are

- Notes: `~/Library/Application Support/Memka/data.json`, backups next to it
- Log, without note texts: `~/Library/Logs/Memka.log`

## Build from source

Needs Xcode 26 or its Swift 6 toolchain.

```bash
swift test
scripts/build_app.sh          # dist-test/Memka.app
```

- `Sources/MemkaCore` has the store, the phrase parser and the list model, without AppKit, covered by tests.
- `Sources/MemkaCloud` exchanges the list through iCloud. It needs a provisioning profile, so your own build works without it.
- `Sources/Memka` has the panels, hotkeys and settings.

Code comments are in Russian.

## License

MIT. Part of [panic-kit](https://panic-kit.com).
