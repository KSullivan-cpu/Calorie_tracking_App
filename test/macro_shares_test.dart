import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/history/history_data.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:flutter_test/flutter_test.dart';

/// Addendum B — carbs % / fats % as shares of macro calories.
final _day = DateTime(2026, 11, 29);

final _targets = PerUserTarget(
  id: 't',
  createdAt: _day,
  updatedAt: _day,
  userId: 'u',
  version: 1,
  calorieTarget: 2000,
  carbsLimitG: 250, // 50% of 2000 kcal
  fatsLimitG: 77.77777777777777, // 35% of 2000 kcal
);

double _shown(DayTotals s, String label) => buildMetricRowsFromTotals(
  s,
  _targets,
).firstWhere((r) => r.label == label).consumed;

void main() {
  // Macro kcal = 100·4 + 40·9 + 60·4 = 1000.
  const mixed = DayTotals(
    calories: 900, // reported calories differ from the macro sum on purpose
    carbsG: 100,
    fatsG: 40,
    proteinG: 60,
  );

  test('shares use macro calories, not reported calories', () {
    final m = macroShares(mixed);
    expect(m.carbs, closeTo(40, 1e-9));
    expect(m.fats, closeTo(36, 1e-9));
    expect(m.protein, closeTo(24, 1e-9));
    expect(m.carbs + m.fats + m.protein, closeTo(100, 1e-9));
  });

  test('calories with no macro grams: 0%, no error', () {
    const s = DayTotals(calories: 500);
    expect(_shown(s, 'Carbs'), 0);
    expect(_shown(s, 'Fats'), 0);
  });

  test('a calories-only entry does not dilute the shares', () {
    const s = DayTotals(calories: 1400, carbsG: 100, fatsG: 40, proteinG: 60);
    expect(_shown(s, 'Carbs'), closeTo(40, 1e-9));
  });

  test('limits are unchanged (still % of the calorie target)', () {
    final rows = buildMetricRowsFromTotals(mixed, _targets);
    double limit(String l) => rows.firstWhere((r) => r.label == l).target!;
    expect(limit('Carbs'), closeTo(50, 1e-9));
    expect(limit('Fats'), closeTo(35, 1e-9));
  });

  test('History shows the same shares', () {
    final h = buildHistoryDays(
      from: DateTime(2026, 11, 24),
      today: DateTime(2026, 11, 30, 15),
      food: [
        FoodEntry(
          id: 'f',
          createdAt: _day,
          updatedAt: _day,
          userId: 'u',
          version: 1,
          entryTimestamp: DateTime(2026, 11, 29, 12),
          quantity: 1,
          unit: FoodUnit.item,
          calories: 900,
          proteinG: 60,
          carbsG: 100,
          fatsG: 40,
          fiberG: 0,
          addedSugarG: 0,
          fruitCups: 0,
          veggieCups: 0,
          name: 'x',
          mealType: MealType.lunch,
          isVerified: true,
        ),
      ],
      water: const [],
      weights: const [],
    ).firstWhere((h) => h.day == _day);
    final by = {
      for (final l in expandedTotals(h, _targets, DateTime(2026, 11, 30, 15)))
        l.label: l.value,
    };
    expect(by['Carbs'], '40 / 50 % of cals');
    expect(by['Fats'], '36 / 35 % of cals');
  });
}
