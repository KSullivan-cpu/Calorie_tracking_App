import 'package:calorie_tracking_app/features/editing/edit_format.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 21, 16, 30); // a Monday

  test('windowDays: today + 6 previous days, newest first', () {
    final d = windowDays(now);
    expect(d.length, 7);
    expect(d.first, DateTime(2026, 12, 21));
    expect(d.last, DateTime(2026, 12, 15));
    expect(d.last, editWindowStart(now));
  });

  test('dayChipLabel', () {
    expect(dayChipLabel(DateTime(2026, 12, 21), now), 'Today');
    expect(dayChipLabel(DateTime(2026, 12, 20), now), 'Yesterday');
    expect(dayChipLabel(DateTime(2026, 12, 18), now), 'Fri 12/18');
    expect(dayChipLabel(DateTime(2026, 12, 15), now), 'Tue 12/15');
  });

  test('editWindowErrorText', () {
    expect(editWindowErrorText(EditWindowError.future),
        'That time is in the future');
    expect(editWindowErrorText(EditWindowError.outsideWindow),
        'Pick a time within the last 7 days');
  });
}
