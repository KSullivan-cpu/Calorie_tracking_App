import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 21, 14, 30);
  final start = DateTime(2026, 12, 15); // today + 6 previous days

  group('editWindowStart', () {
    test('is local midnight six calendar days back', () {
      expect(editWindowStart(now), start);
    });
    test('crosses a month boundary', () {
      expect(editWindowStart(DateTime(2026, 12, 3, 9)), DateTime(2026, 11, 27));
    });
    test('stays at midnight across the spring DST change (2026-03-08)', () {
      final s = editWindowStart(DateTime(2026, 3, 10, 8));
      expect(s, DateTime(2026, 3, 4));
      expect(s.hour, 0);
    });
    test('stays at midnight across the fall DST change (2026-11-01)', () {
      final s = editWindowStart(DateTime(2026, 11, 3, 8));
      expect(s, DateTime(2026, 10, 28));
      expect(s.hour, 0);
    });
  });

  group('checkEditable', () {
    test('exactly at window start is inside', () {
      expect(checkEditable(start, now), isNull);
    });
    test('1 ms before window start is outside', () {
      expect(checkEditable(start.subtract(const Duration(milliseconds: 1)), now),
          EditWindowError.outsideWindow);
    });
    test('now is inside', () {
      expect(checkEditable(now, now), isNull);
    });
    test('the 2026-12-14 test entry is outside on 2026-12-21', () {
      expect(checkEditable(DateTime(2026, 12, 14, 12), now),
          EditWindowError.outsideWindow);
    });
  });

  group('checkNewTime', () {
    test('now and window start are allowed', () {
      expect(checkNewTime(now, now), isNull);
      expect(checkNewTime(start, now), isNull);
    });
    test('1 minute in the future is refused', () {
      expect(checkNewTime(now.add(const Duration(minutes: 1)), now),
          EditWindowError.future);
    });
    test('before the window start is refused', () {
      expect(checkNewTime(start.subtract(const Duration(minutes: 1)), now),
          EditWindowError.outsideWindow);
    });
  });

  group('ageing out mid-edit (E9)', () {
    test('an entry editable at 23:59 is blocked once midnight passes', () {
      final entry = DateTime(2026, 12, 15, 8); // oldest day in the window
      expect(checkEditable(entry, DateTime(2026, 12, 21, 23, 59)), isNull);
      expect(checkEditable(entry, DateTime(2026, 12, 22, 0, 0)),
          EditWindowError.outsideWindow);
    });
  });
}
