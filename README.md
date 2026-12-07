https://github.com/kholonkin-dacha/datapocket/releases/download/v.1.0/dataAudioPocket-v.1.0.apk
**App language:** Russian only (English UI is not available yet).

Sorry! I'm going to add English support, but it'll take a little more time. :)))
# DataMusicPocket

A simple, no-nonsense **backing-track player for musicians**. It plays your tracks with four large, hard-to-miss buttons, keeps a library synced from local & SMB/NAS folders, and automatically keeps the phone **quiet** (calls, notifications, alarm) while it is connected to Bluetooth speakers.

> Technical / architecture docs: [SUMMARY.md](SUMMARY.md).

## Features

- **Manual playback only** — no auto-advance, no accidental track changes: the user is always in control.
- **Four large buttons** that change function depending on the state (see below).
- **Track title and position** — current track, `mm:ss / mm:ss` and a progress bar.
- **Volume ±2%** with the same buttons while playing (Android `STREAM_MUSIC`).
- **Quiet mode** — while the app is alive and a Bluetooth audio device is connected, ring/notification/alarm volumes are lowered automatically; media (your tracks) is never touched.
- **Library from local & SMB/NAS folders** — add local folders or scan the network for SMB shares and mirror them onto the phone.
- **File browser** — open audio in the built-in player, other files in the system viewer; rename/delete files.
- **Share in** — receive files from other apps, and save a shared link either by downloading the file (when the link points to one) or by saving a small `.html` shortcut.
- **Screen stays awake** — useful on stage.

## Player buttons

| Button   | Stopped / Paused       | Playing                |
| -------- | ---------------------- | ---------------------- |
| A (up)   | Previous track         | Volume **+2%**         |
| B        | Play / Resume          | Pause                  |
| C        | Stop (rewind to start) | Stop (rewind to start) |
| D (down) | Next track             | Volume **−2%**         |

When a track ends, playback **stops** and rewinds to the start — the next track never starts on its own. When the app goes to the background, playback pauses.

## Requirements

- An Android phone.
- A Bluetooth speaker / PA system (to use the quiet mode).
- A local Wi-Fi network (for SMB scanning).

## Install

1. Download `app-release.apk` from the **Releases** page.
2. Allow installation from unknown sources when prompted.
3. On first launch, allow **local network** access so the app can scan for SMB shares.

> The current APK is signed with a debug key (fine for sideloading/testing); it is **not** suitable for Google Play.

## How to use

1. **Add a local folder** (or scan the network for an SMB share and sync it).
2. **Open the folder** — audio files open in the built-in player.
3. **Play** — use the four buttons. While playing, the up/down buttons control volume ±2%.
4. The phone goes quiet automatically when a Bluetooth speaker is connected and the app is open.

You can also **share** a file or a link to DataMusicPocket from another app to save it into a chosen folder.

## Quiet mode (volume behaviour)

Active only when a Bluetooth audio device is connected and the app is alive:

| App state             | Ring | Notifications | Alarm    |
| --------------------- | ---- | ------------- | -------- |
| On screen             | 0%   | 0%            | 0%       |
| In background (alive) | ~15% | ~15%          | 0%       |
| Closed                | ~50% | ~50%          | restored |

Media volume (`STREAM_MUSIC`, your tracks) is never changed. Vibration and ringer mode are left untouched. Original volumes are restored when Bluetooth disconnects or the app is closed without Bluetooth.

## Limitations

- No auto-advance / crossfade / playlist automation by design — control is manual.
- Playback pauses when the app goes to the background.
- The SMB password is never stored; enter it each session.
- Saving a link downloads the file only when the link points to a real file; online viewers / auth-protected documents can't be downloaded (the app offers to save the link instead).
- Quiet mode only acts while a Bluetooth audio device is connected.

## Build from source

Requires the Flutter SDK.

```bash
flutter pub get
flutter run                  # debug on device/emulator
flutter test                 # tests
flutter build apk --release  # -> build/app/outputs/flutter-apk/app-release.apk
```

Regenerate the launcher icon (legacy set from `assets/icon/icon.png`):

```bash
dart run flutter_launcher_icons
```

## Links

- [SUMMARY.md](SUMMARY.md) — full technical overview.
- [brief_audioPlayer.md](brief_audioPlayer.md), [aboutApp.md](aboutApp.md), [aboutAudioPlayer.md](aboutAudioPlayer.md) — original design notes.

## License

Not specified yet. Add a `LICENSE` file (e.g. MIT) if you plan to distribute the source.

---

## Кратко по-русски

**DataMusicPocket** — простой плеер бэкинг-треков для музыкантов: четыре крупные кнопки, библиотека из локальных и SMB/NAS-папок с синхронизацией, автоматическое «затихание» телефона (звонок/уведомления/будильник) при подключении к Bluetooth-колонке и незатухающий экран. Воспроизведение только ручное, без автоперехода; при уходе в фон — пауза. Установка: скачать `app-release.apk` из Releases. Полное техническое описание — в [SUMMARY.md](SUMMARY.md).

