import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fmtClock', () {
    expect(fmtClock(DateTime(2026, 12, 1, 0, 5)), '12:05 AM');
    expect(fmtClock(DateTime(2026, 12, 1, 12, 0)), '12:00 PM');
    expect(fmtClock(DateTime(2026, 12, 1, 20, 0)), '8:00 PM');
  });

  test('fmtFastDuration', () {
    expect(fmtFastDuration(const Duration(minutes: 35)), '35 min');
    expect(fmtFastDuration(const Duration(hours: 14, minutes: 59)), '14 h');
    expect(fmtFastDuration(const Duration(hours: 24)), '1 day');
    expect(fmtFastDuration(const Duration(hours: 38)), '1 day 14 h');
    expect(fmtFastDuration(const Duration(hours: 51)), '2 days 3 h');
  });

  test('fastingSinceLine (Mon 30 Nov 2026 20:00 → Wed 2 Dec 10:00)', () {
    expect(
        fastingSinceLine(
            DateTime(2026, 11, 30, 20, 0), DateTime(2026, 12, 2, 10, 0)),
        'Fasting since Mon 8:00 PM · 1 day 14 h');
  });

  test('fastingChipText', () {
    expect(
        fastingChipText(
            DateTime(2026, 11, 30, 20, 0), DateTime(2026, 12, 2, 10, 0)),
        'Fasting · 1 day 14 h');
  });

  test('monthFastingLine pluralises', () {
    expect(monthFastingLine(const MonthFasting(2, 5)),
        '2 fasts · 5 days fasting');
    expect(monthFastingLine(const MonthFasting(1, 1)),
        '1 fast · 1 day fasting');
  });
}
