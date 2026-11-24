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
- [ ] **You:** test on the phone and on Windows (see checklist at the end)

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

## Week 8 · Release & bonus

- [x] Release signing from `android/key.properties` (see README)
- [x] README: features, shortcuts, build and install steps
- [x] Bonus: sleep timer (15–90 min, tested)
- [x] Bonus: synced lyrics from a matching `.lrc` file (parser tested)
- [x] Bonus: export/import playlists as JSON; songs matched by file name,
      then title + artist (tested across "devices")
- [ ] **You:** run the checklist below on the phone and on Windows
- [ ] **You:** create the release keystore, `flutter build apk --release`,
      install, then `git tag v1.0.0`

## Player & editor pack (2026-10-27)

Plan: `~/.claude/plans/saya-mau-nambah-fitur-synchronous-waffle.md`.
Test results are in `CATATAN.md`.

- [x] Phase 0: scan whole device, hide folders, UTF-16 title fix (bc18446)
- [x] Phase 2: queue sheet, play next, play all, ⋮ menu, multi-select,
      hide songs (18abf1e)
- [x] Phase 3: all-files access, delete, edit tags/cover/lyrics, rename
      (468c17c)
- [x] Phase 4: speed, pitch, equalizer, bass boost (reverb dropped: too
      weak on Samsung). Saved EQ/bass sounding weaker after a restart fixed
      in 7aa306d. Known limit: Samsung's equalizer clicks when switched and
      stutters a little while a slider moves
- [x] Phase 5: skins, accent color, color from cover (tested on the phone)
- [x] Phase 6: ringtone cutter (re-encodes to .m4a, optional fade) and
      fade between songs (tested on the phone)
- [ ] **You:** Windows: speed, pitch, skins, fade between songs

## UI overhaul (2026-10-28 → 29)

Tested on the phone unless marked otherwise. Results are in `CATATAN.md`.

- [x] Stage 1: Plus Jakarta Sans, rounded icons, shared corner radii
      (053cfc8)
- [x] Stage 2: mini player, fields, song menu, popups, snackbars (9887395)
- [x] Library header and quiet scan (32851a6); sort sheet (27d323b); year,
      size and play count sorts with an A–Z strip, schema 2 (9b434b2)
- [x] Now Playing (5fd65f6)
- [x] Settings in cards, folder pages (61f336d)
- [x] Favorites sort, playlist covers and header (c77cf20)
- [x] Version tag (ID3 TIT3), schema 3 (36fbec2); the migration kept
      favorites, playlists and play counts on the phone
- [x] Edit song: discard check, cards, Change cover (2af837e)
- [x] Ringtone in cards (6a2dae0)
- [ ] Polish pass over every screen
- [ ] **You:** Windows: wide layout of Settings, Now Playing and playlists

## BitChord-inspired pack (2026-11-24 → 25)

Ideas taken from BitChord (GPL-3, Kotlin), written fresh in Flutter; no code
copied. Checked in tests and a stress run (10,000 songs, text at 200%,
320 px to 1920 px, every skin); **not yet tried on the phone**.

- [x] Glass bars, floating mini player and tab bar (folds while scrolling),
      blurred and moving cover backgrounds, Apple-style lyrics, glass menus
      and dialogs; Settings › Performance › Reduce blur
- [x] Laptop layout like desktop music apps: sidebar with playlists, player
      bar along the bottom, lyrics/queue panel; right click opens ⋮; phones
      on their side get it too, Now Playing side by side
- [x] Pull Now Playing up from the mini player; haptics
- [x] Home tab (recently played, most played, recently added, albums,
      artists), album and artist pages, Replay (month and year), schema 4
      (plays table) and 5 (its indexes)
- [x] Hi-Fi colors, the raised-bar logo and new app icons, cassette-sleeve
      covers for songs without one, artist from "Artist - Title" names
- [x] Settings grouped into pages
- [x] Search: accents ignored; sorts once, then filters as you type
- [ ] **On hold:** YouTube search and playback. Built behind
      `onlineFeaturesReady` (off): YouTube stops most music after about a
      minute for youtube_explode_dart 3.1.0. Retry after an update.
- [ ] **You:** phone test: migration to schema 5 keeps playlists, favorites
      and play counts; blur and moving background stay smooth on the A34;
      pull-up and Back in the landscape layout

## Test checklist (from the plan, chapter 7)

Playback
- [ ] Play, pause, next, previous, seek
- [ ] Auto-next to the end of the list
- [ ] Shuffle and all three repeat modes
- [ ] Broken / deleted file is skipped with a message
- [ ] Song without tags and without cover
- [ ] File names with special characters / emoji

Background (Android)
- [ ] Screen off for 30 minutes, music keeps playing
- [ ] Controls in the notification and on the lock screen
- [ ] Incoming call → pause → resume
- [ ] Unplug headphones → pause

Data
- [ ] Force-close the app → last song and position come back
- [ ] Add an MP3 → Rescan → it shows up
- [ ] Delete an MP3 → Rescan → gone from the list and playlists
- [ ] Playlists: create, fill, reorder, delete

Devices
- [ ] Android 16 (and an older Android if available)
- [ ] Airplane mode / no internet
- [ ] Windows: resize the window (phone ↔ laptop layout), shortcuts
- [ ] 500+ songs: scrolling and search stay smooth

## Ideas for v1.1

Done in the player & editor pack: equalizer, fade between songs, edit
ID3 tags, theme from the cover; album and artist views and play statistics
came with the BitChord pack. Still open: home screen widget, sharing lyrics
as a picture, a VU-meter seek bar, FLAC/M4A/OGG/WAV, phone ↔ laptop sync over
local Wi-Fi, a real crossfade (two players overlapping), an equalizer of
our own (no click when switched), move "(… Remix)" from titles into the
version, "Playing from …" on Now Playing.

## Handy commands

```bash
flutter doctor                       # check setup
flutter run -d windows               # run on the laptop
flutter run                          # run on the connected phone
flutter analyze && flutter test      # before every commit
dart run build_runner build          # after changing drift tables (week 6+)
```
