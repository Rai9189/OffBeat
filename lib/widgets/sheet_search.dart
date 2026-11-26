import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The pill search field of the cover and lyrics sheets, like the
/// Library's: search icon in front, a clear button while there is text.
class SheetSearchField extends StatelessWidget {
  const SheetSearchField({
    super.key,
    required this.controller,
    required this.onSearch,
  });

  final TextEditingController controller;
  final VoidCallback onSearch;

  static final _pill = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.pill),
    borderSide: BorderSide.none,
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => onSearch(),
      decoration: InputDecoration(
        hintText: 'Artist and title',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(Icons.search_rounded),
        border: _pill,
        enabledBorder: _pill,
        focusedBorder: _pill,
        suffixIcon: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => controller.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: controller.clear,
                ),
        ),
      ),
    ),
  );
}

/// The small "look on Google" pill under the results.
class GooglePill extends StatelessWidget {
  const GooglePill({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Center(
        child: FilledButton.tonalIcon(
          onPressed: onPressed,
          icon: const Icon(Icons.travel_explore_rounded, size: 18),
          label: Text(label),
        ),
      ),
    ),
  );
}
