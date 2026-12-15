import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/data/lookup/food_match.dart';
import 'package:calorie_tracking_app/data/lookup/portion_scaler.dart';

/// "1 item" sizing picks a whole-item measure before a partial one.
void main() {
  FoodMatch m(List<(String, double)> measures) => FoodMatch(
        description: 'Kiwi fruit, raw',
        caloriesPer100g: 64,
        measures: [
          for (final (d, g) in measures)
            HouseholdMeasure(description: d, gramWeight: g),
        ],
      );

  test('kiwi: "1 medium" beats an earlier "1 slice"', () {
    final g = resolveGramsFromMatch(
        m([('1 slice', 7), ('1 medium', 69)]), 1, FoodUnit.item);
    expect(g, 69);
  });

  test('whole-item keywords outrank piece / slice regardless of order', () {
    expect(
        resolveGramsFromMatch(
            m([('1 piece', 10), ('1 large', 90), ('1 slice', 7)]),
            2,
            FoodUnit.item),
        180);
  });

  test('slice-only food still sizes by the slice (bread)', () {
    expect(resolveGramsFromMatch(m([('1 slice', 28)]), 2, FoodUnit.item), 56);
  });

  test('cups unchanged; g / oz exact', () {
    expect(
        resolveGramsFromMatch(
            m([('1 slice', 7), ('1 cup, sliced', 180)]), 1, FoodUnit.cups),
        180);
    expect(resolveGramsFromMatch(m([]), 50, FoodUnit.g), 50);
  });
}
