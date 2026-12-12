import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/widgets/idle_video_loop.dart';

// billing_cafe phase_plan/tv_idle_videos.md. A fake player stands in for
// video_player (no platform channel in tests): each fake records itself, and
// the test makes it start / end / fail.
const _base = 'https://github.com/wncc-cloud/cafe-tv-videos/releases/download/tv-v1/';
String v(int n) => '${_base}v$n.mp4';

class FakePlay {
  FakePlay(this.url, this.sound, this.loop, this.onStarted, this.onEnded, this.onError);
  final String url;
  bool sound;
  bool loop;
  final VoidCallback onStarted;
  final VoidCallback onEnded;
  final void Function(String) onError;
}

class _FakePlayer extends StatefulWidget {
  const _FakePlayer({super.key, required this.make, required this.sound, required this.loop});
  final FakePlay Function() make;
  final bool sound;
  final bool loop;
  @override
  State<_FakePlayer> createState() => _FakePlayerState();
}

class _FakePlayerState extends State<_FakePlayer> {
  late final FakePlay play = widget.make(); // created once per State = once per "player"
  @override
  void didUpdateWidget(covariant _FakePlayer old) {
    super.didUpdateWidget(old);
    play.sound = widget.sound;
    play.loop = widget.loop;
  }

  @override
  Widget build(BuildContext context) => Text('playing ${play.url.split('/').last}');
}

class Harness {
  final plays = <FakePlay>[]; // every player ever created, in order
  final problems = <String>[];
  final position = IdleLoopPosition();
  FakePlay get current => plays.last;

  Widget loop(List<String> urls, {bool sound = false, Duration retry = const Duration(minutes: 1)}) =>
      IdleVideoLoop(
        key: const ValueKey('idle-video-loop'),
        urls: urls,
        sound: sound,
        position: position,
        fallback: const Text('LOGO'),
        onProblem: problems.add,
        allFailedRetry: retry,
        playerBuilder: ({key, required url, required sound, required loop, required onStarted, required onEnded, required onError}) =>
            _FakePlayer(
              key: key,
              sound: sound,
              loop: loop,
              make: () {
                final p = FakePlay(url, sound, loop, onStarted, onEnded, onError);
                plays.add(p);
                return p;
              },
            ),
      );
}

Future<void> show(WidgetTester t, Widget w) =>
    t.pumpWidget(MaterialApp(home: Scaffold(body: w)));

void main() {
  testWidgets('plays the links in order and loops back to the first', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2), v(3)]));
    expect(h.current.url, v(1));
    for (final next in [v(2), v(3), v(1), v(2)]) {
      h.current.onStarted();
      h.current.onEnded();
      await t.pump();
      expect(h.current.url, next);
    }
    expect(h.problems, isEmpty);
  });

  testWidgets('one video: ONE player that repeats by itself (loop on), no second decoder', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1)]));
    h.current.onStarted();
    await t.pump(const Duration(minutes: 10));
    expect(h.plays.length, 1);
    expect(h.current.loop, isTrue);
  });

  testWidgets('several videos: loop off, so each one ends and the next starts', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2)]));
    expect(h.current.loop, isFalse);
  });

  testWidgets('one video -> Admin adds a second: same player stops repeating, then the next plays', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1)]));
    h.current.onStarted();
    await show(t, h.loop([v(1), v(2)]));
    expect(h.plays.length, 1, reason: 'v1 is still listed: no restart');
    expect(h.current.loop, isFalse);
    h.current.onEnded();
    await t.pump();
    expect(h.current.url, v(2));
  });

  testWidgets('a stalled video gets ONE immediate retry with a fresh player (the box refused it once)', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1)]));
    h.current.onError('not playing after 20 s');
    await t.pump();
    expect(h.plays.length, 2);
    expect(h.current.url, v(1));
    h.current.onStarted();
    await t.pump();
    expect(find.text('LOGO'), findsOneWidget, reason: 'logo stays underneath');
    expect(h.problems.length, 1);
  });

  testWidgets('the logo shows until the first frame, then the video is visible', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1)]));
    Opacity opacity() => t.widget<Opacity>(find.ancestor(of: find.text('playing v1.mp4'), matching: find.byType(Opacity)));
    expect(find.text('LOGO'), findsOneWidget);
    expect(opacity().opacity, 0);
    h.current.onStarted();
    await t.pump();
    expect(opacity().opacity, 1);
  });

  testWidgets('10 redraws with new list objects (the 1-second ticker) = still 1 player', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2)]));
    h.current.onStarted();
    for (var i = 0; i < 10; i++) {
      await show(t, h.loop(List.of([v(1), v(2)]))); // equal content, new object
    }
    expect(h.plays.length, 1, reason: 'no restart on redraw');
  });

  testWidgets('sound switch changes the volume of the SAME player, no restart', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1)]));
    expect(h.current.sound, isFalse);
    await show(t, h.loop([v(1)], sound: true));
    expect(h.plays.length, 1);
    expect(h.current.sound, isTrue);
  });

  testWidgets('a bad video is skipped and reported; the loop goes on', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2), v(3)]));
    h.current.onError('could not open');
    await t.pump();
    expect(h.current.url, v(1), reason: 'one retry first');
    h.current.onError('could not open');
    await t.pump();
    expect(h.current.url, v(2));
    expect(h.problems.length, 2);
    expect(h.problems.every((p) => p.contains('v1.mp4')), isTrue);
    h.current.onStarted();
    h.current.onEnded();
    await t.pump();
    expect(h.current.url, v(3));
  });

  testWidgets('every video failing (after its retry): logo, then ONE retry after 1 minute', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2)]));
    for (var i = 0; i < 4; i++) {
      h.current.onError('x'); // v1, v1 retry, v2, v2 retry
      await t.pump();
    }
    expect(find.textContaining('playing'), findsNothing);
    expect(find.text('LOGO'), findsOneWidget);
    final made = h.plays.length;
    await t.pump(const Duration(seconds: 50));
    expect(h.plays.length, made, reason: 'no hammering before the wait');
    await t.pump(const Duration(seconds: 11));
    expect(h.plays.length, made + 1);
    expect(h.current.url, v(1));
  });

  testWidgets('an order interrupts; when the board empties, play goes on with the NEXT video', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2), v(3)]));
    h.current.onStarted(); // v1 playing
    await show(t, const Text('ORDER BOARD')); // the screen swaps the loop out
    expect(find.textContaining('playing'), findsNothing);
    await show(t, h.loop([v(1), v(2), v(3)]));
    expect(h.current.url, v(2));
  });

  testWidgets('Admin changes the list: the playing video carries on if still listed', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2), v(3)]));
    h.current.onStarted(); // v1
    await show(t, h.loop([v(4), v(1), v(5)]));
    expect(h.plays.length, 1, reason: 'v1 is still in the list: no restart');
    h.current.onEnded();
    await t.pump();
    expect(h.current.url, v(5), reason: 'continues after v1 in the NEW order');
  });

  testWidgets('Admin removes the playing video: the next one starts at once', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2)]));
    await show(t, h.loop([v(7), v(8)]));
    expect(h.plays.length, 2);
    expect([v(7), v(8)], contains(h.current.url));
  });

  testWidgets('a late callback from a removed player is ignored', (t) async {
    final h = Harness();
    await show(t, h.loop([v(1), v(2)]));
    final old = h.current;
    await show(t, const Text('ORDER BOARD'));
    old.onEnded(); // the disposed loop must not crash or advance
    old.onError('late');
    await t.pump();
    expect(h.problems, isEmpty);
  });
}
