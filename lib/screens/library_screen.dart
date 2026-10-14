import 'package:flutter/material.dart';

import '../core/theme.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('OffBeat')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('No music yet', style: textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                'Pick a folder with your MP3 files to get started.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: OffBeatColors.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              // Wired up in week 2 (folder picker + scanner).
              const FilledButton(
                onPressed: null,
                child: Text('Choose music folder'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
