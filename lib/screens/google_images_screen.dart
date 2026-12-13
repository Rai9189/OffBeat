import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../widgets/dialogs.dart';
import '../services/cover_search.dart';
import '../widgets/picture_size_note.dart';
import '../widgets/toast.dart';

/// Google Images inside the app (Android). Long-press a picture to use it
/// as the cover; returns its bytes.
class GoogleImagesScreen extends StatefulWidget {
  const GoogleImagesScreen({super.key, required this.query});

  final String query;

  static Route<Uint8List> route(String query) =>
      MaterialPageRoute(builder: (_) => GoogleImagesScreen(query: query));

  @override
  State<GoogleImagesScreen> createState() => _GoogleImagesScreenState();
}

class _GoogleImagesScreenState extends State<GoogleImagesScreen> {
  /// Sends the address of a long-pressed picture to [_onPicked]. Google
  /// shows a small preview first; once a picture is tapped, its big version
  /// loads from the original site.
  static const _script = '''
    if (!window.offBeatHooked) {
      window.offBeatHooked = true;
      document.addEventListener('contextmenu', function (e) {
        var img = e.target.closest && e.target.closest('img');
        if (!img) return;
        e.preventDefault();
        OffBeat.postMessage(img.currentSrc || img.src);
      }, true);
    }
  ''';

  late final WebViewController _controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..addJavaScriptChannel(
      'OffBeat',
      onMessageReceived: (message) => _onPicked(message.message),
    )
    ..setNavigationDelegate(
      NavigationDelegate(
        onPageFinished: (_) => _controller.runJavaScript(_script),
        onProgress: (progress) => setState(() => _progress = progress),
      ),
    )
    ..loadRequest(
      Uri.https('www.google.com', '/search', {
        'tbm': 'isch',
        'q': widget.query,
      }),
    );

  int _progress = 0;
  bool _downloading = false;

  Future<void> _onPicked(String url) async {
    if (_downloading || url.isEmpty) return;
    // A data: address is Google's own small preview, never the original.
    final ImageProvider image = url.startsWith('data:')
        ? MemoryImage(Uri.parse(url).data!.contentAsBytes())
        : NetworkImage(url);
    final use = await showDialog<bool>(
      context: context,
      builder: (context) => GlassAlert(
        title: 'Use this picture?',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.small),
              child: Image(image: image),
            ),
            PictureSizeNote(
              image: image,
              hint:
                  "This may be Google's small preview. Tap the picture, "
                  'wait until the big one has loaded, then press and hold it.',
            ),
          ],
        ),
        actions: [
          GlassAlertAction(
            'Use as cover',
            bold: true,
            onTap: () => Navigator.of(context).pop(true),
          ),
          GlassAlertAction(
            'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
    if (use != true || !mounted) return;

    setState(() => _downloading = true);
    try {
      final bytes = await downloadBytes(url);
      if (mounted) Navigator.of(context).pop(bytes);
    } catch (error) {
      if (!mounted) return;
      setState(() => _downloading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        toast(failureMessage("Couldn't download this picture.", error)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Google Images'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _progress < 100 || _downloading
              ? LinearProgressIndicator(
                  minHeight: 2,
                  value: _downloading ? null : _progress / 100,
                )
              : const SizedBox(height: 2),
        ),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Tap a picture to open it big, then press and hold it to use '
              'it as the cover.',
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
