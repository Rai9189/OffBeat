import 'package:flutter/widgets.dart';

import '../core/theme.dart';
import '../core/utils/song_filter.dart';

/// The search text, for the song rows under it to mark what matched. Only
/// the Library puts one up; other lists have nothing to mark.
class SearchHighlight extends InheritedWidget {
  const SearchHighlight({super.key, required this.query, required super.child});

  final String query;

  static String queryOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SearchHighlight>()?.query ??
      '';

  @override
  bool updateShouldNotify(SearchHighlight oldWidget) =>
      oldWidget.query != query;
}

/// [text] with the parts matching the search ([query], or the nearest
/// [SearchHighlight]'s) bold in the accent, so a result shows why it
/// is there.
TextSpan highlightedSpan(BuildContext context, String text, {String? query}) {
  final matches = searchMatches(
    text,
    query ?? SearchHighlight.queryOf(context),
  );
  if (matches.isEmpty) return TextSpan(text: text);
  final hit = TextStyle(
    color: context.colors.primary,
    fontWeight: FontWeight.w800,
  );
  final spans = <TextSpan>[];
  var from = 0;
  for (final (start, end) in matches) {
    if (start > from) spans.add(TextSpan(text: text.substring(from, start)));
    spans.add(TextSpan(text: text.substring(start, end), style: hit));
    from = end;
  }
  if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
  return TextSpan(children: spans);
}
