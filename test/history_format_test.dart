import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/history/history_data.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';

/// Slice 4 Stage 4b — compact header copy (FSD §3.5 H2, §4.1 T6).
DateTime at(int day, int h) => DateTime(2026, 11, day, h);
final today = DateTime(2026, 11, 30, 15);

PerUserTarget targets({int? cal = 2000, double? protein = 100, double? water = 64}) =>
    PerUserTarget(
      id: 't', createdAt: at(1, 0), updatedAt: at(1, 0), userId: 'u',
      version: 1, calorieTarget: cal, proteinTarget: protein,
      waterTarget: water,
    );

FoodEntry food(DateTime t, double kcal, double protein) => FoodEntry(
      id: '$t$kcal', createdAt: t, updatedAt: t, userId: 'u', version: 1,
      entryTimestamp: t, quantity: 1, unit: FoodUnit.item, calories: kcal,
      proteinG: protein, carbsG: 0, fatsG: 0, fiberG: 0, addedSugarG: 0,
      fruitCups: 0, veggieCups: 0, name: 'x', mealType: MealType.lunch,
      isVerified: true,
    );

WaterEntry water(DateTime t, double oz) => WaterEntry(
      id: '$t$oz', createdAt: t, updatedAt: t, userId: 'u', version: 1,
      entryTimestamp: t, amount: oz,
    );

WeightEntry weight(DateTime t, double lbs) => WeightEntry(
      id: '$t$lbs', createdAt: t, updatedAt: t, userId: 'u', version: 1,
      entryTimestamp: t, weight: lbs,
    );

HistoryDay dayFor(int d,
        {List<FoodEntry> f = const [],
        List<WaterEntry> w = const [],
        List<WeightEntry> k = const []}) =>
    buildHistoryDays(
            from: DateTime(2026, 11, 24), today: today,
            food: f, water: w, weights: k)
        .firstWhere((h) => h.day == DateTime(2026, 11, d));

void main() {
  test('labels', () {
    expect(historyDayLabel(at(30, 1), today), 'Today');
    expect(historyDayLabel(at(29, 1), today), 'Yesterday');
    expect(historyDayLabel(at(24, 1), today), 'Tue, Nov 24');
  });

  test('completed counted day: all segments', () {
    final h = dayFor(29,
        f: [food(at(29, 12), 1800, 120)],
        w: [water(at(29, 9), 40)],
        k: [weight(at(29, 7), 180.2)]);
    // Calories (stay-under) met, Protein met, Water missed → 2 of 3.
    expect(compactHeader(h, targets(), today),
        '1800 / 2000 kcal · 2 of 3 met · 40 / 64 oz water · 180.2 lbs');
  });

  test('today reads "so far"', () {
    final h = dayFor(30, f: [food(at(30, 8), 500, 20)]);
    expect(compactHeader(h, targets(), today),
        '500 / 2000 kcal · 1 of 3 met so far · 0 / 64 oz water');
  });

  test('no food → No data; logged water / weight still show', () {
    expect(compactHeader(dayFor(28), targets(), today), 'No data');
    final h = dayFor(27, w: [water(at(27, 9), 12.5)], k: [weight(at(27, 7), 181)]);
    expect(compactHeader(h, targets(), today),
        'No data · 12.5 / 64 oz water · 181.0 lbs');
  });

  test('untargeted → value only; nothing scored → met omitted', () {
    final h = dayFor(29, f: [food(at(29, 12), 1800, 120)], w: [water(at(29, 9), 40)]);
    expect(compactHeader(h, targets(cal: null, protein: null, water: null), today),
        '1800 kcal · 40 oz water');
    expect(compactHeader(h, null, today), '1800 kcal · 40 oz water');
  });

  group('expanded totals (4c)', () {
    test('completed day: 8 food lines in Today order + water + weight', () {
      final h = dayFor(29,
          f: [food(at(29, 12), 1800, 120)],
          w: [water(at(29, 9), 40)],
          k: [weight(at(29, 7), 180)]);
      final lines = expandedTotals(h, targets(), today);
      expect(lines.map((l) => l.label), [
        'Fruit', 'Veggies', 'Protein', 'Fiber', 'Added sugar', 'Carbs',
        'Fats', 'Calories', 'Water', 'Weight',
      ]);
      final by = {for (final l in lines) l.label: l};
      expect(by['Protein']!.value, '120 / 100 g');
      expect(by['Protein']!.met, isTrue);
      expect(by['Fruit']!.value, '0 cups');
      expect(by['Fruit']!.met, isNull); // untargeted
      expect(by['Calories']!.value, '1800 / 2000 kcal');
      expect(by['Calories']!.met, isTrue);
      expect(by['Water']!.value, '40 / 64 oz');
      expect(by['Water']!.met, isFalse);
      expect(by['Weight']!.value, '180.0 lbs');
      expect(by['Weight']!.met, isNull);
    });

    test('today: no met marks', () {
      final h = dayFor(30, f: [food(at(30, 8), 500, 200)]);
      expect(expandedTotals(h, targets(), today).every((l) => l.met == null),
          isTrue);
    });

    test('no food: only what was logged; empty day → nothing', () {
      final h = dayFor(27, w: [water(at(27, 9), 12)]);
      expect(expandedTotals(h, targets(), today).map((l) => l.label),
          ['Water']);
      expect(expandedTotals(dayFor(28), targets(), today), isEmpty);
    });
  });
}
