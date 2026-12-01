import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

/// Hand-checked cases for Slice 4 FSD §3.3 / §4.3 / §4.4.
WeightPoint p(int month, int day, double lbs, [int hour = 7]) =>
    WeightPoint(DateTime(2026, month, day, hour), lbs);

void main() {
  group('weightAvgEndingOn (7 days incl. end day, ≥2 readings)', () {
    final today = DateTime(2026, 11, 30);

    test('no readings → null', () {
      expect(weightAvgEndingOn([], today), isNull);
    });

    test('one reading in window → null ("—")', () {
      expect(weightAvgEndingOn([p(11, 30, 198)], today), isNull);
    });

    test('Nov 24 is inside (day 7), Nov 23 is outside', () {
      // Window = Nov 24..30. 200 (Nov 23) excluded.
      final r = [p(11, 23, 200), p(11, 24, 199), p(11, 27, 198), p(11, 30, 197)];
      // (199 + 198 + 197) / 3 = 198.0
      expect(weightAvgEndingOn(r, today), closeTo(198.0, 1e-9));
    });

    test('includes today', () {
      final r = [p(11, 28, 199.0), p(11, 30, 198.0, 23)];
      expect(weightAvgEndingOn(r, today), closeTo(198.5, 1e-9));
    });

    test('readings after the end day are ignored', () {
      final r = [p(11, 20, 201), p(11, 22, 199), p(11, 30, 190)];
      // End Nov 22 → window Nov 16..22 → (201 + 199) / 2 = 200
      expect(weightAvgEndingOn(r, DateTime(2026, 11, 22)), closeTo(200, 1e-9));
    });
  });

  group('thirtyDayChange', () {
    test('fewer than 2 readings → null', () {
      expect(thirtyDayChange([]), isNull);
      expect(thirtyDayChange([p(11, 30, 198)]), isNull);
    });

    test('< 30 days of history → since first reading', () {
      final c = thirtyDayChange([p(11, 10, 202.4), p(11, 20, 200), p(11, 30, 198.0)])!;
      expect(c.sinceFirst, isTrue);
      expect(c.days, 20);
      expect(c.delta, closeTo(-4.4, 1e-9));
    });

    test('picks the reading closest to 30 days before the latest', () {
      // Latest Nov 30; 30 days before = Oct 31.
      // Oct 28 (gap 3), Nov 2 (gap 2) → Nov 2 wins; span 28 days.
      final c = thirtyDayChange([
        p(10, 1, 210), p(10, 28, 203), p(11, 2, 202.2), p(11, 30, 198.0),
      ])!;
      expect(c.sinceFirst, isFalse);
      expect(c.days, 28);
      expect(c.delta, closeTo(-4.2, 1e-9));
    });

    test('tie → earlier reading', () {
      // Oct 29 and Nov 2 are both 2 days from Oct 31 → Oct 29 (span 32).
      final c = thirtyDayChange([
        p(10, 1, 210), p(10, 29, 204), p(11, 2, 202), p(11, 30, 198),
      ])!;
      expect(c.days, 32);
      expect(c.delta, closeTo(-6, 1e-9));
    });

    test('exactly 30 days of history uses the 30-day rule', () {
      final c = thirtyDayChange([p(10, 31, 205), p(11, 30, 198)])!;
      expect(c.sinceFirst, isFalse);
      expect(c.days, 30);
      expect(c.delta, closeTo(-7, 1e-9));
    });
  });

  group('startNowChange', () {
    test('empty → null', () => expect(startNowChange([]), isNull));

    test('first vs latest', () {
      final s = startNowChange([p(9, 1, 210.4), p(10, 1, 204), p(11, 30, 198.0)])!;
      expect(s.start, 210.4);
      expect(s.now, 198.0);
      expect(s.change, closeTo(-12.4, 1e-9));
    });
  });

  test('calendarDaysBetween is DST-safe (Nov 1 2026 US fall back)', () {
    expect(calendarDaysBetween(DateTime(2026, 10, 31, 23), DateTime(2026, 11, 2, 0, 30)), 2);
  });
}
