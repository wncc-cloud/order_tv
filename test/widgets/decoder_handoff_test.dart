import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/widgets/idle_video_player.dart';

// 1.0.10: a new idle video player must wait until the old one has released the
// TV's hardware decoder (a low-end box played once, then only the logo).
void main() {
  test('the first player does not wait', () {
    fakeAsync((async) {
      var ready = false;
      DecoderHandoff().waitTurn().then((_) => ready = true);
      async.flushMicrotasks();
      expect(ready, isTrue);
    });
  });

  test('the next player waits until the old one is released', () {
    fakeAsync((async) {
      final gate = DecoderHandoff();
      final release = Completer<void>();
      gate.releasing(release.future);
      var ready = false;
      gate.waitTurn().then((_) => ready = true);
      async.elapse(const Duration(milliseconds: 500));
      expect(ready, isFalse, reason: 'old decoder still held');
      release.complete();
      async.flushMicrotasks();
      expect(ready, isTrue);
    });
  });

  test('a release that hangs never blocks the loop for more than maxWait', () {
    fakeAsync((async) {
      final gate = DecoderHandoff(maxWait: const Duration(seconds: 3));
      gate.releasing(Completer<void>().future); // never completes
      var ready = false;
      gate.waitTurn().then((_) => ready = true);
      async.elapse(const Duration(seconds: 2));
      expect(ready, isFalse);
      async.elapse(const Duration(seconds: 2));
      expect(ready, isTrue);
    });
  });

  test('a release that fails still lets the next player start', () {
    fakeAsync((async) {
      final gate = DecoderHandoff();
      gate.releasing(Future<void>.error(StateError('dispose failed')));
      var ready = false;
      gate.waitTurn().then((_) => ready = true);
      async.flushMicrotasks();
      expect(ready, isTrue);
    });
  });
}
