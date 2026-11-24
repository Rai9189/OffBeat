// just_audio has called StreamAudioSource experimental for years; it is the
// only way to hand the player bytes that are fetched on demand.
// ignore_for_file: experimental_member_use

import 'dart:io';

import 'package:just_audio/just_audio.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/song.dart';

/// Search and audio from YouTube, without an account.
///
/// This goes through youtube_explode_dart, not an official API: when YouTube
/// changes its pages it can stop working until that package is updated.
class YouTube {
  YouTube._();

  static final instance = YouTube._();

  final _yt = YoutubeExplode();
  final _http = HttpClient();

  /// Stream addresses by video id. YouTube's links expire after a few hours,
  /// so each is kept for one.
  final _streams =
      <String, ({Uri url, int size, String type, DateTime fetched})>{};

  /// Videos matching [query], as songs. Live streams are left out: they
  /// can't be played as a song.
  Future<List<Song>> search(String query) async {
    final results = await _yt.search.search(query);
    return [
      for (final video in results)
        if (!video.isLive)
          Song.youtube(
            videoId: video.id.value,
            title: video.title,
            channel: video.author,
            duration: video.duration,
            // 16:9 without the black bands of the larger 4:3 thumbnails,
            // so a square crop shows only the picture.
            thumbnail: video.thumbnails.mediumResUrl,
          ),
    ];
  }

  /// The audio-only stream of [videoId]. AAC (mp4) is preferred, since every
  /// player handles it; Opus (webm) otherwise.
  Future<({Uri url, int size, String type})> stream(String videoId) async {
    final cached = _streams[videoId];
    if (cached != null &&
        DateTime.now().difference(cached.fetched) < const Duration(hours: 1)) {
      return (url: cached.url, size: cached.size, type: cached.type);
    }
    final manifest = await _yt.videos.streamsClient.getManifest(
      VideoId(videoId),
    );
    final audio = manifest.audioOnly;
    final mp4 = audio.where((s) => s.container == StreamContainer.mp4);
    final best = (mp4.isNotEmpty ? mp4 : audio).withHighestBitrate();
    final stream = (
      url: best.url,
      size: best.size.totalBytes,
      type: best.container == StreamContainer.mp4 ? 'audio/mp4' : 'audio/webm',
      fetched: DateTime.now(),
    );
    _streams[videoId] = stream;
    return (url: stream.url, size: stream.size, type: stream.type);
  }

  /// Reads bytes [start] up to (not including) [end] of [videoId]'s audio.
  Future<StreamAudioResponse> read(String videoId, int? start, int? end) async {
    final stream = await this.stream(videoId);
    final from = start ?? 0;
    final to = end ?? stream.size;
    final request = await _http.getUrl(stream.url);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-${to - 1}');
    final response = await request.close();
    if (response.statusCode >= 400) {
      // The link may have expired early: fetch a fresh one next time.
      _streams.remove(videoId);
      throw HttpException('YouTube answered ${response.statusCode}');
    }
    return StreamAudioResponse(
      sourceLength: stream.size,
      contentLength: to - from,
      offset: from,
      stream: response,
      contentType: stream.type,
    );
  }
}

/// A YouTube song for the player. Its stream address is only looked up when
/// the player first reads it, so a queue of online songs starts at once.
class YouTubeAudioSource extends StreamAudioSource {
  YouTubeAudioSource(this.videoId, {super.tag});

  final String videoId;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) =>
      YouTube.instance.read(videoId, start, end);
}
