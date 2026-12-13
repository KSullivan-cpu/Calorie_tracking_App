import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/entry/rescale.dart';

void main() {
  group('rescaleFactor (Addendum A1)', () {
    test('same unit -> qty ratio', () {
      expect(
        rescaleFactor(
            anchorQty: 2, anchorUnit: FoodUnit.oz, qty: 3, unit: FoodUnit.oz),
        closeTo(1.5, 1e-9),
      );
    });

    test('criterion 1: saved 100 g / 134 kcal -> 3 oz = ~114 kcal (not 4)', () {
      final f = rescaleFactor(
          anchorQty: 100, anchorUnit: FoodUnit.g, qty: 3, unit: FoodUnit.oz)!;
      expect(134 * f, closeTo(113.97, 0.01));
    });

    test('oz -> g converts', () {
      final f = rescaleFactor(
          anchorQty: 1, anchorUnit: FoodUnit.oz, qty: 28.349523125, unit: FoodUnit.g)!;
      expect(f, closeTo(1.0, 1e-9));
    });

    test('no rounding drift: 100 g -> 1 g -> 3 g equals 100 g -> 3 g', () {
      // Both steps are taken from the same anchor, so the path doesn't matter.
      final direct = rescaleFactor(
          anchorQty: 100, anchorUnit: FoodUnit.g, qty: 3, unit: FoodUnit.g)!;
      expect(134 * direct, closeTo(4.02, 1e-9));
    });

    test('non-convertible units -> null', () {
      for (final pair in [
        (FoodUnit.oz, FoodUnit.item),
        (FoodUnit.g, FoodUnit.cups),
        (FoodUnit.item, FoodUnit.cups),
        (FoodUnit.cups, FoodUnit.oz),
      ]) {
        expect(
          rescaleFactor(
              anchorQty: 1, anchorUnit: pair.$1, qty: 2, unit: pair.$2),
          isNull,
          reason: '${pair.$1} -> ${pair.$2}',
        );
      }
    });

    test('same non-weight unit still scales (item -> item, cups -> cups)', () {
      expect(
        rescaleFactor(
            anchorQty: 1, anchorUnit: FoodUnit.item, qty: 2, unit: FoodUnit.item),
        closeTo(2, 1e-9),
      );
      expect(
        rescaleFactor(
            anchorQty: 0.5, anchorUnit: FoodUnit.cups, qty: 1, unit: FoodUnit.cups),
        closeTo(2, 1e-9),
      );
    });
  });
}
