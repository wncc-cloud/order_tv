import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/widgets/tv_status_overlay.dart';

Widget _app({DateTime? updatedAt, bool offline = false, bool publisherMissing = false}) => MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned.fill(
            child: TvStatusOverlay(updatedAt: updatedAt, offline: offline, publisherMissing: publisherMissing),
          ),
        ]),
      ),
    );

void main() {
  testWidgets('healthy: only the small "Updated" line', (tester) async {
    await tester.pumpWidget(_app(updatedAt: DateTime(2026, 10, 3, 20, 42)));
    expect(find.text('Updated 8:42 pm'), findsOneWidget);
    expect(find.byKey(const Key('tv-offline-dot')), findsNothing);
    expect(find.byKey(const Key('tv-publisher-missing')), findsNothing);
  });

  testWidgets('before the first server snapshot there is no "Updated" line', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.byKey(const Key('tv-updated-at')), findsNothing);
  });

  testWidgets('offline: only a small red dot, NO text customers could read', (tester) async {
    await tester.pumpWidget(_app(offline: true));
    expect(find.byKey(const Key('tv-offline-dot')), findsOneWidget);
    expect(find.textContaining('offline'), findsNothing);
    expect(find.textContaining('internet'), findsNothing);
  });

  testWidgets('online: no dot', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.byKey(const Key('tv-offline-dot')), findsNothing);
  });

  testWidgets('Counter not updating: the amber bar, English then Hindi', (tester) async {
    await tester.pumpWidget(_app(publisherMissing: true));
    expect(find.byKey(const Key('tv-publisher-missing')), findsOneWidget);
    expect(find.text('Counter tablet not updating the TV'), findsOneWidget);
    expect(find.text('काउंटर टैबलेट टीवी अपडेट नहीं कर रहा'), findsOneWidget);
  });

  testWidgets('it is non-interactive (the TV has no touch targets): taps pass through', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Stack(children: [
          Positioned.fill(child: GestureDetector(onTap: () => taps++, child: const ColoredBox(color: Colors.black))),
          const Positioned.fill(child: TvStatusOverlay(updatedAt: null, offline: true, publisherMissing: true)),
        ]),
      ),
    ));
    await tester.tapAt(const Offset(400, 300));
    expect(taps, 1);
  });
}
