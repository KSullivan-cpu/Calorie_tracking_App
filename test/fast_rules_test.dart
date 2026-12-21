import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 3, 17, 0);

  group('checkPickedTime', () {
    test('now and the window start are allowed (Slice 5 XR-2)', () {
      expect(checkPickedTime(now, now), isNull);
      expect(checkPickedTime(DateTime(2026, 11, 27), now), isNull);
    });
    test('future refused', () {
      expect(checkPickedTime(now.add(const Duration(minutes: 1)), now),
          FastRuleError.future);
    });
    test('before the window start refused', () {
      expect(checkPickedTime(DateTime(2026, 11, 26, 23, 59), now),
          FastRuleError.tooFarBack);
    });
  });

  group('checkEnd', () {
    final start = DateTime(2026, 12, 2, 20, 0);
    test('after start, inside window', () {
      expect(checkEnd(now, start, now), isNull);
    });
    test('equal to start refused', () {
      expect(checkEnd(start, start, now), FastRuleError.endNotAfterStart);
    });
    test('before start refused', () {
      expect(checkEnd(start.subtract(const Duration(hours: 1)), start, now),
          FastRuleError.endNotAfterStart);
    });
    test('window errors win over ordering', () {
      expect(checkEnd(now.add(const Duration(hours: 1)), start, now),
          FastRuleError.future);
    });
  });

  group('overlapsLast (LG-3)', () {
    final lastEnd = DateTime(2026, 12, 3, 8, 0);
    test('no previous fast or a running one → no overlap', () {
      expect(overlapsLast(now, null), isFalse);
    });
    test('start at the last end overlaps', () {
      expect(overlapsLast(lastEnd, lastEnd), isTrue);
    });
    test('start before the last end overlaps', () {
      expect(overlapsLast(lastEnd.subtract(const Duration(hours: 2)), lastEnd),
          isTrue);
    });
    test('start after the last end is a new fast', () {
      expect(overlapsLast(lastEnd.add(const Duration(minutes: 1)), lastEnd),
          isFalse);
    });
  });

  group('fastEditable (Slice 5 §3.6)', () {
    test('running is always editable', () {
      expect(fastEditable(null, now), isTrue);
    });
    test('end inside the window is editable', () {
      expect(fastEditable(DateTime(2026, 11, 27, 6), now), isTrue);
    });
    test('end before the window is not', () {
      expect(fastEditable(DateTime(2026, 11, 26, 23), now), isFalse);
    });
  });

  group('checkStartEdit (IC-2)', () {
    final end = DateTime(2026, 12, 2, 8, 0);
    final start = DateTime(2026, 12, 1, 20, 0);
    test('unchanged start passes, even if locked', () {
      final old = DateTime(2026, 11, 25, 20);
      expect(checkStartEdit(old, old, end, now), isNull);
    });
    test('start inside the window may move earlier', () {
      expect(checkStartEdit(start, DateTime(2026, 11, 28), end, now), isNull);
    });
    test('start before the window start is locked', () {
      final old = DateTime(2026, 11, 25, 20);
      expect(checkStartEdit(old, DateTime(2026, 11, 28), end, now),
          FastRuleError.startLocked);
    });
    test('may not move before the window start', () {
      expect(checkStartEdit(start, DateTime(2026, 11, 26, 12), end, now),
          FastRuleError.tooFarBack);
    });
    test('may not reach or pass the end', () {
      expect(checkStartEdit(start, end, end, now),
          FastRuleError.endNotAfterStart);
    });
  });
}
