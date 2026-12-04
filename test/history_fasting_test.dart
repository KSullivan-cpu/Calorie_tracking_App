import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/history/history_data.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int day, [int hour = 0]) => DateTime(2026, 12, day, hour);

void main() {
  // Fast Tue 1 Dec 20:00 → Thu 3 Dec 08:00; History shows Dec 1–4.
  final days = buildHistoryDays(
    from: d(1),
    today: d(4),
    now: d(4, 12),
    fasts: [FastSpan(d(1, 20), d(3, 8), id: 'f1')],
  );
  HistoryDay on(int day) => days.firstWhere((h) => h.day == d(day));

  test('tag on every overlapped day, not after', () {
    expect([for (final h in days) h.fasting], [false, true, true, true]);
  });

  test('start time on the start day, end time on the end day', () {
    expect(on(1).fastStarts.single.id, 'f1');
    expect(on(1).fastEnds, isEmpty);
    expect(on(3).fastEnds.single.id, 'f1');
    expect(on(2).fastStarts, isEmpty);
    expect(on(2).fastEnds, isEmpty);
  });

  test('a middle day with nothing logged: "No data · Fasting", no entries',
      () {
    expect(on(2).isEmpty, isTrue);
    expect(compactHeader(on(2), null, d(4)), 'No data · Fasting');
  });

  test('a start / end day is not empty (fast lines listed)', () {
    expect(on(1).isEmpty, isFalse);
    expect(on(3).isEmpty, isFalse);
  });
}
