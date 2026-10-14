# OffBeat

Offline MP3 player for Android and Windows, built with Flutter.

No account, no streaming, no internet. OffBeat plays the MP3 files that are
already on your device.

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

## Project layout

```
lib/
├── main.dart           # entry point (ProviderScope)
├── app.dart            # MaterialApp, theme, home screen
├── core/               # theme colors + small helpers
├── models/             # Song, Playlist
├── services/           # audio handler, library scanner, storage (drift)
├── providers/          # Riverpod state the UI listens to
├── screens/            # full pages
└── widgets/            # reusable UI pieces
assets/logo/            # app logo
```

Rule of thumb: screens and widgets never call the audio player or the
database directly. They go through providers.
