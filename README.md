# OffBeat

Offline MP3 player for Android and Windows, built with Flutter.

No account, no streaming, no internet. OffBeat plays the MP3 files that are
already on your device.

## Features

- Scans the whole phone storage (Music folder on Windows, or any folder you
  pick) for MP3 files, including subfolders,
  once; **Rescan** picks up new and deleted files
- Title, artist, album, duration and cover from ID3 tags
- Mini player, Now Playing screen, queue with auto-next, shuffle and
  repeat (off / all / one)
- Keeps playing in the background, with controls in the notification, on
  the lock screen and on headset buttons (Android); pauses for calls and
  when headphones are unplugged
- Favorites, playlists (drag to reorder, swipe to remove), search and sort
- Continues where you left off
- Laptop layout (sidebar + Now Playing panel) and keyboard shortcuts
- Dark and light theme
- Bonus: sleep timer, synced lyrics from `.lrc` files, export/import
  playlists between devices

### Keyboard shortcuts

| Key | Action |
|---|---|
| Space | Play / pause |
| ← / → | Seek 5 seconds |
| Ctrl + ← / Ctrl + → | Previous / next song |
| Ctrl + F | Search the library |
| Media keys | Play/pause, previous, next |

### Lyrics

Put an `.lrc` file next to the song with the same name
(`My Song.mp3` + `My Song.lrc`). Now Playing then shows a **Show lyrics**
button.

## Run

```bash
flutter pub get
flutter run            # pick your phone or "Windows" as the device
```

## Test

```bash
flutter analyze
flutter test
```

## Build and install

### Android APK

1. One time: create a release key and keep it (and its passwords) safe.
   If it is lost, updates can't be installed over the old app.

   ```bash
   keytool -genkey -v -keystore C:\Users\<you>\offbeat-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias offbeat
   ```

2. Create `android/key.properties` (it is git-ignored, never commit it):

   ```properties
   storePassword=<password>
   keyPassword=<password>
   keyAlias=offbeat
   storeFile=C:/Users/<you>/offbeat-release.jks
   ```

3. Build and install:

   ```bash
   flutter build apk --release
   flutter install            # or copy the APK to the phone
   ```

   The APK is `build/app/outputs/flutter-apk/app-release.apk`.
   Without `key.properties` the release APK is signed with the debug key.

### Windows

```bash
flutter build windows --release
```

Copy the whole `build/windows/x64/runner/Release/` folder (the `.exe` needs
the files next to it), e.g. to `C:\Apps\OffBeat`, and create a shortcut to
`offbeat.exe` on the desktop or in the Start menu.

## Project layout

```
lib/
├── main.dart           # entry point: audio service, audio session, ProviderScope
├── app.dart            # MaterialApp, themes, keyboard shortcuts
├── core/               # theme colors, helpers (durations, search/sort, .lrc)
├── models/             # Song, Playlist, repeat mode
├── services/           # audio handler, library scanner, lyrics, transfer
│   └── storage/        # drift database + repositories
├── providers/          # Riverpod state the UI listens to
├── screens/            # full pages
└── widgets/            # reusable UI pieces
assets/logo/            # logo (SVG)
assets/icon/            # icon and splash PNGs (from tool/render_icons.py)
```

Rule of thumb: screens and widgets never use just_audio or drift directly.
They go through providers and repositories.

After changing a database table, regenerate the drift code:

```bash
dart run build_runner build
```
