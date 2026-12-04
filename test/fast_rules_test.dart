import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 3, 17, 0);

  group('checkPickedTime', () {
    test('now and 48 h back are allowed', () {
      expect(checkPickedTime(now, now), isNull);
      expect(checkPickedTime(now.subtract(kFastBackEdit), now), isNull);
    });
    test('future refused', () {
      expect(checkPickedTime(now.add(const Duration(minutes: 1)), now),
          FastRuleError.future);
    });
    test('more than 48 h back refused', () {
      expect(
          checkPickedTime(
              now.subtract(kFastBackEdit + const Duration(minutes: 1)), now),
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
}
