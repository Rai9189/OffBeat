# OffBeat · progress notes

## Decisions

| Topic            | Choice                                   |
|------------------|------------------------------------------|
| Platforms        | Android (main, tested on Android 16) + Windows |
| Package id       | `com.rai9189.offbeat`                    |
| UI language      | English                                  |
| State management | `flutter_riverpod` (use `Notifier`, not `StateNotifier`) |
| Database         | `drift` (SQLite), added in week 6        |
| Audio on Windows | `just_audio` + `just_audio_media_kit`     |
| Colors / logo    | Defined only in `lib/core/theme.dart` and `assets/logo/` so they are easy to change |

## Week 1 · Setup ✅ (code side)

- [x] Flutter project created (Android + Windows)
- [x] Folder structure from the plan
- [x] Dark OffBeat theme (`lib/core/theme.dart`)
- [x] Logo in `assets/logo/offbeat.svg`, shown on the empty library screen
- [x] `formatDuration` helper + unit tests
- [x] Laptop setup: Flutter, Android SDK (command-line tools, no Android
      Studio), JDK 25, VS Build Tools 2026
- [x] App runs on the phone (Samsung A34, Android 16) and on Windows

Laptop paths: project in `E:\dev\OffBeat`, Android SDK in `E:\dev\Android`,
Gradle cache in `E:\dev\gradle`, pub cache in `E:\dev\pub-cache`.

## Week 2 · Scan folder & play songs

- [x] Audio read permissions (`READ_MEDIA_AUDIO`, `READ_EXTERNAL_STORAGE` ≤ API 32)
- [x] Runtime permission request (`permission_handler`)
- [x] `Song` model (title from file name for now)
- [x] `LibraryScanner`: recursive `.mp3` search in a background isolate + tests
- [x] "Scan my music" (Music + Download) and "Choose music folder" (`file_picker`)
- [x] Song list, tap to play, current song highlighted
- [x] Player: `just_audio` (+ `just_audio_media_kit` on Windows)
- [x] Seek bar + play/pause, previous, next
- [ ] **You:** test on the phone and on Windows

Known limits (fixed in later weeks):
- Folders are not remembered yet; scan again after restarting the app (week 6).
- Music stops when the app goes to the background (week 5).
- Title is the file name; artist/album/cover come in week 3.

## Next: week 3

ID3 metadata, cover art, mini player, Now Playing screen.

## Handy commands

```bash
flutter doctor                       # check setup
flutter run -d windows               # run on the laptop
flutter run                          # run on the connected phone
flutter analyze && flutter test      # before every commit
dart run build_runner build          # after changing drift tables (week 6+)
```
