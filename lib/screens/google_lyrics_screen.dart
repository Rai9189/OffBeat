import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Google search inside the app (Android): select and copy the lyrics, then
/// "Use copied lyrics" returns the copied text.
class GoogleLyricsScreen extends StatefulWidget {
  const GoogleLyricsScreen({super.key, required this.query});

  final String query;

  static Route<String> route(String query) =>
      MaterialPageRoute(builder: (_) => GoogleLyricsScreen(query: query));

  @override
  State<GoogleLyricsScreen> createState() => _GoogleLyricsScreenState();
}

class _GoogleLyricsScreenState extends State<GoogleLyricsScreen> {
  int _progress = 0;

  late final WebViewController _controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setNavigationDelegate(
      NavigationDelegate(
        onProgress: (progress) => setState(() => _progress = progress),
      ),
    )
    ..loadRequest(Uri.https('www.google.com', '/search', {'q': widget.query}));

  Future<void> _useCopied() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nothing copied yet. Select the lyrics and tap Copy.'),
        ),
      );
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Search lyrics'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _progress < 100
              ? LinearProgressIndicator(minHeight: 2, value: _progress / 100)
              : const SizedBox(height: 2),
        ),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Press and hold the lyrics, select them all and tap Copy. '
              'Then tap "Use copied lyrics".',
              textAlign: TextAlign.center,
            ),
          ),
          Expanded(child: WebViewWidget(controller: _controller)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _useCopied,
                  icon: const Icon(Icons.content_paste_rounded),
                  label: const Text('Use copied lyrics'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
