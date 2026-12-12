// phase14 14-F T1 / T3 — when the TV says "offline" and "Counter not updating".
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/logic/tv_health.dart';

void main() {
  final now = DateTime(2026, 10, 3, 20, 42);

  group('isTvOffline (T1)', () {
    test('a healthy TV: last snapshot from the server and the heartbeat fine', () {
      expect(isTvOffline(fromCacheSince: null, heartbeatFailed: false, now: now), isFalse);
    });

    test('an IDLE board is never "offline": no snapshots for minutes proves nothing (R49)', () {
      // The board sent nothing for an hour but the last one came from the server:
      // fromCacheSince is null, so nothing shouts.
      expect(isTvOffline(fromCacheSince: null, heartbeatFailed: false, now: now), isFalse);
    });

    test('(a) cache snapshots for more than 20 s: offline', () {
      expect(
        isTvOffline(fromCacheSince: now.subtract(const Duration(seconds: 21)), heartbeatFailed: false, now: now),
        isTrue,
      );
    });

    test('a brief cache snapshot (the replay after a resubscribe) is not offline', () {
      expect(
        isTvOffline(fromCacheSince: now.subtract(const Duration(seconds: 5)), heartbeatFailed: false, now: now),
        isFalse,
      );
      expect(
        isTvOffline(fromCacheSince: now.subtract(const Duration(seconds: 20)), heartbeatFailed: false, now: now),
        isFalse,
        reason: 'exactly 20 s is not yet "more than 20 s"',
      );
    });

    test('(b) the last heartbeat failing or timing out: offline, even with a fresh snapshot', () {
      expect(isTvOffline(fromCacheSince: null, heartbeatFailed: true, now: now), isTrue);
    });
  });

  group('isPublisherMissing (T3)', () {
    final changed = now.subtract(const Duration(minutes: 6));

    test('board unchanged for over 5 min, café open, TV connected: the Counter is not updating', () {
      expect(
        isPublisherMissing(publishedAtChangedAt: changed, cafeOpen: true, tvOffline: false, now: now),
        isTrue,
      );
    });

    test('within 5 min: quiet', () {
      expect(
        isPublisherMissing(
          publishedAtChangedAt: now.subtract(const Duration(minutes: 4, seconds: 59)),
          cafeOpen: true,
          tvOffline: false,
          now: now,
        ),
        isFalse,
      );
    });

    test('a closed café or an unknown café state never warns (a quiet night is normal)', () {
      expect(isPublisherMissing(publishedAtChangedAt: changed, cafeOpen: false, tvOffline: false, now: now), isFalse);
    });

    test('while the TV itself is offline the TV cannot blame the Counter', () {
      expect(isPublisherMissing(publishedAtChangedAt: changed, cafeOpen: true, tvOffline: true, now: now), isFalse);
    });

    test('a billing app that does not sign the board yet (no publishedAt ever seen) never triggers it', () {
      expect(isPublisherMissing(publishedAtChangedAt: null, cafeOpen: true, tvOffline: false, now: now), isFalse);
    });
  });

  group('formatUpdatedAt', () {
    test('12-hour clock, lower-case am / pm, no leading zero on the hour', () {
      expect(formatUpdatedAt(DateTime(2026, 10, 3, 20, 42)), '8:42 pm');
      expect(formatUpdatedAt(DateTime(2026, 10, 3, 9, 5)), '9:05 am');
      expect(formatUpdatedAt(DateTime(2026, 10, 3, 0, 0)), '12:00 am');
      expect(formatUpdatedAt(DateTime(2026, 10, 3, 12, 30)), '12:30 pm');
    });
  });
}
