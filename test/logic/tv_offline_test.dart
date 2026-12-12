// phase14 follow-up — hide the board while offline; never show what the TV remembers.
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/logic/tv_offline.dart';
import 'package:kitchen_display/models/display_controls.dart';

final _t0 = DateTime(2026, 10, 3, 20, 0, 0);
DateTime _at(int seconds) => _t0.add(Duration(seconds: seconds));

void main() {
  group('BoardGate', () {
    test('start-up: hidden until the first SERVER snapshot, and plain black for the first 8 s', () {
      final g = BoardGate(startedAt: _t0);
      expect(g.update(offline: false, lastServerSnapshotAt: null, now: _at(1)), isTrue);
      expect(g.showOfflineScreen(_at(1)), isFalse, reason: 'a normal start must not flash the message');
      expect(g.showOfflineScreen(_at(9)), isTrue, reason: 'still nothing from the server after 8 s');

      expect(g.update(offline: false, lastServerSnapshotAt: _at(10), now: _at(10)), isFalse);
      expect(g.showOfflineScreen(_at(10)), isFalse);
    });

    test('a server snapshot that arrived BEFORE the first tick still counts', () {
      final g = BoardGate(startedAt: _t0);
      expect(g.update(offline: false, lastServerSnapshotAt: _at(0), now: _at(1)), isTrue,
          reason: 'not newer than the start: wait for a later one');
      expect(g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(2)), isFalse);
    });

    test('offline: hidden with the message; back online it stays hidden until a NEWER server snapshot', () {
      final g = BoardGate(startedAt: _t0);
      g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(3));
      expect(g.hidden, isFalse);

      expect(g.update(offline: true, lastServerSnapshotAt: _at(2), now: _at(100)), isTrue);
      expect(g.showOfflineScreen(_at(100)), isTrue);

      // the connection is back (offline = false) but the last server answer is OLD
      expect(g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(160)), isTrue);
      expect(g.showOfflineScreen(_at(160)), isTrue, reason: 'still the Admin message, never the old board');

      expect(g.update(offline: false, lastServerSnapshotAt: _at(165), now: _at(166)), isFalse);
      expect(g.showOfflineScreen(_at(166)), isFalse);
    });

    test('a short blip that never reaches "offline" never hides the board', () {
      final g = BoardGate(startedAt: _t0);
      g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(3));
      for (var s = 4; s < 60; s++) {
        expect(g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(s)), isFalse);
      }
    });

    test('safety valve: back online but no server snapshot for 4 min -> the board is shown again', () {
      final g = BoardGate(startedAt: _t0);
      g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(3));
      g.update(offline: true, lastServerSnapshotAt: _at(2), now: _at(100));
      g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(110));
      expect(g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(100 + 239)), isTrue);
      expect(g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(100 + 241)), isFalse);
    });

    test('a second outage hides it again', () {
      final g = BoardGate(startedAt: _t0);
      g.update(offline: false, lastServerSnapshotAt: _at(2), now: _at(3));
      g.update(offline: true, lastServerSnapshotAt: _at(2), now: _at(50));
      g.update(offline: false, lastServerSnapshotAt: _at(60), now: _at(61));
      expect(g.hidden, isFalse);
      expect(g.update(offline: true, lastServerSnapshotAt: _at(60), now: _at(200)), isTrue);
    });
  });

  group('pingDue', () {
    test('open or unknown: every tick', () {
      for (var t = 0; t < 10; t++) {
        expect(pingDue(tick: t, cafeKnownClosed: false), isTrue);
      }
    });
    test('known closed: every 5th tick only (5 min)', () {
      expect([for (var t = 0; t < 10; t++) pingDue(tick: t, cafeKnownClosed: true)],
          [true, false, false, false, false, true, false, false, false, false]);
    });
  });

  group('parseTvOfflineSettings', () {
    test('missing doc / fields = the default text with the loader', () {
      for (final data in <Map<String, dynamic>?>[null, <String, dynamic>{}]) {
        final s = parseTvOfflineSettings(data);
        expect(s.message, 'Updating… please ask at the counter');
        expect(s.showLoader, isTrue);
      }
    });
    test('an empty message with the loader off is a blank screen (the Admin choice)', () {
      final s = parseTvOfflineSettings({'tvOfflineMessage': '', 'tvOfflineShowLoader': false});
      expect(s.message, '');
      expect(s.showLoader, isFalse);
      expect(s.isBlank, isTrue);
    });
    test('text is trimmed and capped at 80 characters', () {
      final s = parseTvOfflineSettings({'tvOfflineMessage': '  ${'x' * 120}  '});
      expect(s.message.length, 80);
    });
    test('wrong types fall back to the defaults, never throw', () {
      final s = parseTvOfflineSettings({'tvOfflineMessage': 5, 'tvOfflineShowLoader': 'yes'});
      expect(s, TvOfflineSettings.defaults);
    });
  });
}
