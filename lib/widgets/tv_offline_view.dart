import 'package:flutter/material.dart';

import '../models/display_controls.dart';

/// Shown INSTEAD of the board while the TV cannot hear the server (and until the
/// first server answer after a start-up): the Admin's message and/or a spinner.
/// Message empty + spinner off = plain black (the small red staff dot is drawn on
/// top by [TvStatusOverlay], whatever this shows). Never shows order data.
class TvOfflineView extends StatelessWidget {
  const TvOfflineView({super.key, required this.settings});

  final TvOfflineSettings settings;

  @override
  Widget build(BuildContext context) {
    if (settings.isBlank) {
      return const ColoredBox(key: Key('tv-offline-blank'), color: Colors.black, child: SizedBox.expand());
    }
    return ColoredBox(
      key: const Key('tv-offline-view'),
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 80),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (settings.message.isNotEmpty)
                Text(
                  settings.message,
                  key: const Key('tv-offline-message'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.bold),
                ),
              if (settings.message.isNotEmpty && settings.showLoader) const SizedBox(height: 40),
              if (settings.showLoader)
                const SizedBox(
                  key: Key('tv-offline-loader'),
                  width: 72,
                  height: 72,
                  child: CircularProgressIndicator(strokeWidth: 6, color: Colors.white70),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
