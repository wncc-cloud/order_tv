import 'package:flutter/material.dart';

import '../logic/tv_health.dart';

/// phase14 14-F (T1 + T3) — what the TV tells the room about itself, drawn over
/// the board:
///  - bottom-right: a small "Updated 8:42 pm" (the last time the server was
///    heard from), so staff can tell a live board from a frozen one;
///  - bottom-center: a small red dot while the TV cannot hear the server (T1). It
///    replaced the "TV offline" banner: customers must not read "no internet", and
///    what they see instead is the Admin's offline message (`TvOfflineView`);
///  - top-center: an amber "Counter tablet not updating the TV" bar (T3).
/// English first, Hindi below. Non-interactive (the TV has no touch targets).
class TvStatusOverlay extends StatelessWidget {
  const TvStatusOverlay({
    super.key,
    required this.updatedAt,
    required this.offline,
    required this.publisherMissing,
  });

  final DateTime? updatedAt;
  final bool offline;
  final bool publisherMissing;

  static const String publisherMissingEn = 'Counter tablet not updating the TV';
  static const String publisherMissingHi = 'काउंटर टैबलेट टीवी अपडेट नहीं कर रहा';

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          if (publisherMissing)
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: _Banner(
                  key: const Key('tv-publisher-missing'),
                  color: const Color(0xFFB26A00),
                  english: publisherMissingEn,
                  hindi: publisherMissingHi,
                ),
              ),
            ),
          if (offline)
            Positioned(
              bottom: 10,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  key: const Key('tv-offline-dot'),
                  width: 18,
                  height: 18,
                  decoration: const BoxDecoration(color: Color(0xFFE53935), shape: BoxShape.circle),
                ),
              ),
            ),
          if (updatedAt != null)
            Positioned(
              bottom: 8,
              right: 14,
              child: Text(
                'Updated ${formatUpdatedAt(updatedAt!)}',
                key: const Key('tv-updated-at'),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.45),
                  fontSize: 16,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({super.key, required this.color, required this.english, required this.hindi});

  final Color color;
  final String english;
  final String hindi;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            english,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
          ),
          Text(hindi, style: const TextStyle(color: Colors.white, fontSize: 20)),
        ],
      ),
    );
  }
}
