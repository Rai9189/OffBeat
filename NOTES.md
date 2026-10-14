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

## Week 3 · Metadata & main UI

- [x] Title, artist, album, duration from ID3 tags (`audio_metadata_reader`);
      falls back to file name and "Unknown artist"
- [x] Covers saved once as files in the app cache (`covers/<md5>.jpg`),
      decoded at display size in lists
- [x] `CoverArt` (logo placeholder) and `SongTile` (highlight + equalizer icon)
- [x] `MiniPlayer` at the bottom, tap opens `NowPlayingScreen`
- [x] Player state lives in `player_provider.dart`; screens never touch just_audio

## Week 4 · Queue, shuffle, repeat

- [x] Whole song list is the queue (`setAudioSources`), auto-next built in
- [x] Shuffle (new random order each time) and repeat off → all → one
- [x] Previous: after 3 s restarts the song, otherwise previous song (tested)
- [x] Broken/deleted files are skipped (`maxSkipsOnError: 3`) with a snackbar
- [x] Empty queue / invalid index ignored; Next on the last song does nothing
      unless repeat all is on

## Week 5 · Background & notification

- [x] Android: `AudioService` + `MediaButtonReceiver` in the manifest,
      `FOREGROUND_SERVICE(_MEDIA_PLAYBACK)` + `WAKE_LOCK`,
      `MainActivity` extends `AudioServiceActivity`
- [x] `OffBeatAudioHandler` extends `BaseAudioHandler`: notification, lock
      screen and headset buttons call the same code as the app
- [x] Notification shows title, artist, album and cover
- [x] `audio_session` (music): pause on calls / unplugged headphones
- [x] `androidStopForegroundOnPause: false` so resuming from the notification
      or a headset never hits Android 12+ background start limits
- [x] Windows: same handler without audio_service (not supported there);
      keyboard media keys handled by the app's shortcuts (week 7)
- If Android still kills playback: turn off battery optimization for OffBeat

## Week 6 · Database, favorites, playlists

- [x] drift (SQLite): `songs`, `playlists`, `playlist_songs` (cascade
      delete), `settings` (key/value) — `lib/services/storage/`
- [x] Repositories with tests (sync scan → add/update/remove, playlists,
      settings)
- [x] Library comes from the database; folders are remembered; Refresh
      rescans and reports added/removed songs
- [x] Bottom navigation: Library · Favorites · Playlists · Settings
- [x] Favorites: heart on each song and on Now Playing, Favorites tab
- [x] Playlists: create, rename, delete; detail screen with play,
      drag-to-reorder, swipe-to-remove (with undo)
- [x] Long-press a song → favorite / add to playlist (or a new one)
- [x] Search (title/artist) and sort (title, artist, recently added)
- [x] Continue from the last song and position; shuffle/repeat remembered

## Week 7 · Polish: laptop, icons, theme

- [x] Widgets use theme colors (`context.colors`); light theme added
- [x] Settings: Appearance (Dark / Light / System, saved) and About
- [x] Wider than 800 px: sidebar (`NavigationRail`) + list + Now Playing panel
- [x] Shortcuts (tested): Space play/pause, ←/→ seek 5 s, Ctrl+←/→ prev/next,
      Ctrl+F search, keyboard media keys (ignored while typing)
- [x] App icon from the logo (`tool/render_icons.py` → `flutter_launcher_icons`):
      legacy + adaptive + monochrome (Android 13+), Windows `.ico`
- [x] Notification icon (`drawable/ic_stat_offbeat.xml`, white bars)
- [x] Dark splash screen (`flutter_native_splash`, Android 12+ too)
- [x] Animated equalizer on the playing song; cover Hero into Now Playing
- [x] 600-song list test: only visible rows are built, scroll stays smooth

If the logo changes: update the shapes in `tool/render_icons.py` and
`assets/logo/offbeat.svg`, then:

```bash
python3 tool/render_icons.py
dart run flutter_launcher_icons
dart run flutter_native_splash:create
```

## Handy commands

```bash
flutter doctor                       # check setup
flutter run -d windows               # run on the laptop
flutter run                          # run on the connected phone
flutter analyze && flutter test      # before every commit
dart run build_runner build          # after changing drift tables (week 6+)
```
