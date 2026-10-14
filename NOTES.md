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
- [ ] **You:** install Flutter, Android Studio (SDK), Visual Studio 2022
      ("Desktop development with C++"), run `flutter doctor`
- [ ] **You:** `flutter run` on the phone and on Windows

## Next: week 2

Permissions, folder picker, MP3 scan, play with `just_audio`.

## Handy commands

```bash
flutter doctor                       # check setup
flutter run -d windows               # run on the laptop
flutter run                          # run on the connected phone
flutter analyze && flutter test      # before every commit
dart run build_runner build          # after changing drift tables (week 6+)
```
