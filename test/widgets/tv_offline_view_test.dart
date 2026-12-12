import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/models/display_controls.dart';
import 'package:kitchen_display/widgets/tv_offline_view.dart';

Widget _app(TvOfflineSettings s) => MaterialApp(home: Scaffold(body: TvOfflineView(settings: s)));

void main() {
  testWidgets('default: the message and the loader', (tester) async {
    await tester.pumpWidget(_app(TvOfflineSettings.defaults));
    expect(find.text('Updating… please ask at the counter'), findsOneWidget);
    expect(find.byKey(const Key('tv-offline-loader')), findsOneWidget);
  });

  testWidgets('message only', (tester) async {
    await tester.pumpWidget(_app(const TvOfflineSettings(message: 'Back soon', showLoader: false)));
    expect(find.text('Back soon'), findsOneWidget);
    expect(find.byKey(const Key('tv-offline-loader')), findsNothing);
  });

  testWidgets('loader only', (tester) async {
    await tester.pumpWidget(_app(const TvOfflineSettings(message: '', showLoader: true)));
    expect(find.byKey(const Key('tv-offline-message')), findsNothing);
    expect(find.byKey(const Key('tv-offline-loader')), findsOneWidget);
  });

  testWidgets('empty message and no loader: plain black, nothing to read', (tester) async {
    await tester.pumpWidget(_app(const TvOfflineSettings(message: '', showLoader: false)));
    expect(find.byKey(const Key('tv-offline-blank')), findsOneWidget);
    expect(find.byType(Text), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
