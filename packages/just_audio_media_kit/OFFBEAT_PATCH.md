Copy of just_audio_media_kit 2.1.0 (MIT, see LICENSE) used through
`dependency_overrides` in OffBeat's pubspec.yaml.

The only change: `JustAudioMediaKit.onPlayerCreated`, called with each new
mpv `Player` (lines marked "OffBeat patch"), so OffBeat can put its
equalizer filter on it. When updating the package, copy the new version
here and add those lines again. The `example` folder was left out.
