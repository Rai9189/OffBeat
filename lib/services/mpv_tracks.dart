import 'package:media_kit/media_kit.dart';

/// The mpv players media_kit made (Windows), so the queue's own can be
/// reached: a karaoke file is added to the playing song as another audio
/// track and switched to, instead of the file being closed and reopened.
final _players = <NativePlayer>[];

/// Called by just_audio_media_kit for each new player.
void rememberMpvPlayer(Player player) {
  if (player.platform case final NativePlayer native) {
    _players
      ..removeWhere((p) => p.disposed)
      ..add(native);
    native.onLoadHooks.add(() async => onMpvLoad?.call(native));
  }
}

/// Runs as an mpv player is about to open a file, which waits for it: the
/// sound set here starts with that song, while the one before may still be
/// heard to its end.
Future<void> Function(NativePlayer player)? onMpvLoad;

/// Whether [player] may be the queue's, [length] songs long.
bool mayBeQueue(NativePlayer player, int length) =>
    length > 1 && player.state.playlist.medias.length == length;

/// The player whose playlist is [length] songs long and at [index]: the
/// queue's. The crossfade and Replay players hold one song each.
NativePlayer? queuePlayer(int length, int index) {
  final found = [
    for (final player in _players)
      if (!player.disposed &&
          player.state.playlist.medias.length == length &&
          player.state.playlist.index == index)
        player,
  ];
  return found.length == 1 ? found.single : null;
}
