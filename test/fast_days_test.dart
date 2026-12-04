import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int month, int day, [int hour = 0]) =>
    DateTime(2026, month, day, hour);

void main() {
  // Hand-checked against Slice 4 FSD §4.5.

  group('ended fast Mon 1 Dec 20:00 → Thu 4 Dec 08:00', () {
    final spans = [FastSpan(d(12, 1, 20), d(12, 4, 8))];
    final now = d(12, 5, 12);

    test('overlaps Dec 1–4 (partial start / end days count)', () {
      expect(fastDays(spans, now), {d(12, 1), d(12, 2), d(12, 3), d(12, 4)});
    });
    test('full fasting days = Dec 2–3 only', () {
      expect(fullFastDays(spans, now), {d(12, 2), d(12, 3)});
    });
  });

  group('running fast Wed 3 Dec 18:00, now Fri 5 Dec 12:00', () {
    final spans = [FastSpan(d(12, 3, 18), null)];
    final now = d(12, 5, 12);

    test('overlaps through today', () {
      expect(fastDays(spans, now), {d(12, 3), d(12, 4), d(12, 5)});
    });
    test('today is not full while running', () {
      expect(fullFastDays(spans, now), {d(12, 4)});
    });
  });

  test('end exactly at midnight does not touch the next day', () {
    final spans = [FastSpan(d(12, 1, 20), d(12, 3))];
    final now = d(12, 5);
    expect(fastDays(spans, now), {d(12, 1), d(12, 2)});
    expect(fullFastDays(spans, now), {d(12, 2)});
  });

  test('same-day fast: one partial day, no full day', () {
    final spans = [FastSpan(d(12, 2, 6), d(12, 2, 18))];
    final now = d(12, 5);
    expect(fastDays(spans, now), {d(12, 2)});
    expect(fullFastDays(spans, now), isEmpty);
  });

  test('two fasts: days unioned', () {
    final spans = [
      FastSpan(d(12, 1, 20), d(12, 2, 8)),
      FastSpan(d(12, 3, 20), d(12, 4, 8)),
    ];
    expect(fastDays(spans, d(12, 5)),
        {d(12, 1), d(12, 2), d(12, 3), d(12, 4)});
    expect(fullFastDays(spans, d(12, 5)), isEmpty);
  });

  group('month counts (G5)', () {
    final spans = [
      FastSpan(d(11, 29, 20), d(12, 2, 8)), // started in November
      FastSpan(d(12, 10, 18), d(12, 11, 6)),
      FastSpan(d(12, 18, 20), null), // running
    ];
    final now = d(12, 20, 10);

    test('December: 2 fasts started; days 1, 2, 10, 11, 18, 19, 20', () {
      final m = monthFasting(spans, d(12, 1), now);
      expect(m.fasts, 2);
      expect(m.days, 7);
    });
    test('November: 1 fast; days 29, 30', () {
      final m = monthFasting(spans, d(11, 1), now);
      expect(m.fasts, 1);
      expect(m.days, 2);
    });
    test('month with no fasts is empty', () {
      expect(monthFasting(spans, d(10, 1), now).isEmpty, isTrue);
    });
  });
}
