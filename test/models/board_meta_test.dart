// phase14 14-F (F2 / T3 / T4) — who published the board and when.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kitchen_display/models/kitchen_order.dart';

void main() {
  group('parseBoardMeta', () {
    test('a signed board gives who published it and when', () {
      final at = DateTime(2026, 10, 3, 20, 40);
      final meta = parseBoardMeta({
        'orders': const [],
        'publishedBy': 'COUNTER',
        'publishedAt': Timestamp.fromDate(at),
      });
      expect(meta.publishedBy, 'COUNTER');
      expect(meta.publishedAt, at);
    });

    test('an unsigned board (an older billing app) or a missing document is simply unknown', () {
      expect(parseBoardMeta({'orders': const []}).publishedAt, isNull);
      expect(parseBoardMeta(null).publishedBy, isNull);
    });

    test('odd values never throw', () {
      final meta = parseBoardMeta({'publishedBy': 5, 'publishedAt': 'yesterday'});
      expect(meta.publishedBy, isNull);
      expect(meta.publishedAt, isNull);
    });

    test('T4: the new keys cannot break the orders parser, so the billing app may ship first', () {
      final orders = parseKitchenOrders({
        'orders': const [],
        'publishedBy': 'KITCHEN',
        'publishedAt': Timestamp.fromDate(DateTime(2026, 10, 3)),
      });
      expect(orders, isEmpty);
    });
  });
}
