Copy of just_audio_media_kit 2.1.0 (MIT, see LICENSE) used through
`dependency_overrides` in OffBeat's pubspec.yaml.

Changes, marked "OffBeat" in the code:

- `JustAudioMediaKit.onPlayerCreated`, called with each new mpv `Player`, so
  OffBeat can put its equalizer filter on it;
- `audio-buffer` is 1 s, against gaps as the laptop goes into standby;
- because of that second, the next song is only told about once it is heard
  (`_ahead` in `mediakit_player.dart`), not when mpv goes on to it;
- songs inserted into the playlist end up where they belong.

When updating the package, copy the new version
here and add those lines again. The `example` folder was left out.
