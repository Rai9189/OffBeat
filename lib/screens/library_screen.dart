import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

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
              SvgPicture.asset(
                'assets/logo/offbeat.svg',
                width: 120,
                height: 120,
                semanticsLabel: 'OffBeat logo',
              ),
              const SizedBox(height: 24),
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
