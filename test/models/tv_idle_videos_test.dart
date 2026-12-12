import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/models/display_controls.dart';

// billing_cafe phase_plan/tv_idle_videos.md
const _base = 'https://github.com/wncc-cloud/cafe-tv-videos/releases/download/tv-v1/';
String v(int n) => '${_base}v$n.mp4';

void main() {
  group('parseTvIdleVideos', () {
    test('no document / no fields = no videos, muted (the logo, as before)', () {
      expect(parseTvIdleVideos(null), TvIdleVideos.none);
      expect(parseTvIdleVideos({'kitchenDisplayEnabled': true}), TvIdleVideos.none);
    });

    test('wrong types never throw: no videos, muted', () {
      final r = parseTvIdleVideos({'tvIdleVideos': v(1), 'tvIdleVideoSound': 'yes'});
      expect(r.urls, isEmpty);
      expect(r.sound, isFalse);
    });

    test('keeps order; trims; drops non-strings, non-https and duplicates; max 10', () {
      final r = parseTvIdleVideos({
        'tvIdleVideos': [v(2), ' ${v(1)} ', 7, 'http://x/a.mp4', v(2), null, ...List.generate(15, (i) => v(10 + i))],
        'tvIdleVideoSound': true,
      });
      expect(r.urls.take(2), [v(2), v(1)]);
      expect(r.urls.length, 10);
      expect(r.urls.toSet().length, 10);
      expect(r.sound, isTrue);
    });

    test('equal by content, so a new list object with the same links is "no change"', () {
      expect(TvIdleVideos(urls: [v(1), v(2)]), TvIdleVideos(urls: [v(1), v(2)]));
      expect(TvIdleVideos(urls: [v(1), v(2)]), isNot(TvIdleVideos(urls: [v(2), v(1)])));
      expect(TvIdleVideos(urls: [v(1)]), isNot(TvIdleVideos(urls: [v(1)], sound: true)));
    });
  });

  group('TvIdleVideosGate (no restart on the 3-minute re-opens)', () {
    test('the first value always passes, even empty from cache', () {
      expect(TvIdleVideosGate().accept(TvIdleVideos.none, fromServer: false), TvIdleVideos.none);
    });

    test('the same list again (re-open, metadata snapshot) is ignored', () {
      final gate = TvIdleVideosGate();
      final a = TvIdleVideos(urls: [v(1), v(2)]);
      expect(gate.accept(a, fromServer: false), a);
      for (var i = 0; i < 20; i++) {
        expect(gate.accept(TvIdleVideos(urls: [v(1), v(2)]), fromServer: i.isEven), isNull);
      }
    });

    test('an empty list from the CACHE does not stop playing videos', () {
      final gate = TvIdleVideosGate();
      gate.accept(TvIdleVideos(urls: [v(1)]), fromServer: true);
      expect(gate.accept(TvIdleVideos.none, fromServer: false), isNull);
    });

    test('an empty list from the SERVER (Admin removed all) passes', () {
      final gate = TvIdleVideosGate();
      gate.accept(TvIdleVideos(urls: [v(1)]), fromServer: true);
      expect(gate.accept(TvIdleVideos.none, fromServer: true), TvIdleVideos.none);
    });

    test('a real change passes: new link, new order, sound switch', () {
      final gate = TvIdleVideosGate();
      gate.accept(TvIdleVideos(urls: [v(1), v(2)]), fromServer: true);
      expect(gate.accept(TvIdleVideos(urls: [v(2), v(1)]), fromServer: false), isNotNull);
      expect(gate.accept(TvIdleVideos(urls: [v(2), v(1)], sound: true), fromServer: false), isNotNull);
      expect(gate.accept(TvIdleVideos(urls: [v(3)], sound: true), fromServer: true), isNotNull);
    });
  });
}
