import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/history/history_data.dart';

/// Slice 4 Stage 4a — History bucketing (FSD §3.5 H1–H3).
DateTime at(int day, int h, [int min = 0]) => DateTime(2026, 11, day, h, min);
final today = DateTime(2026, 11, 30, 15);

FoodEntry food(DateTime t, MealType meal, double kcal) => FoodEntry(
      id: '$t$kcal', createdAt: t, updatedAt: t, userId: 'u', version: 1,
      entryTimestamp: t, quantity: 1, unit: FoodUnit.item, calories: kcal,
      proteinG: 0, carbsG: 0, fatsG: 0, fiberG: 0, addedSugarG: 0,
      fruitCups: 0, veggieCups: 0, name: 'x', mealType: meal,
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

SupplementTaking supp(DateTime t, String name) => SupplementTaking(
      SupplementEntry(
        id: '$t$name', createdAt: t, updatedAt: t, userId: 'u', version: 1,
        entryTimestamp: t, supplementId: name,
      ),
      name,
    );

void main() {
  test('7 days, newest first, empty days included', () {
    final from = historyFrom(today, kHistoryPageDays);
    expect(from, DateTime(2026, 11, 24));
    final days = buildHistoryDays(from: from, today: today);
    expect(days.length, 7);
    expect(days.first.day, DateTime(2026, 11, 30));
    expect(days.last.day, DateTime(2026, 11, 24));
    expect(days.every((d) => d.isEmpty && !d.input.counted), isTrue);
  });

  test('load more extends the range by 7', () {
    final from = historyFrom(today, 14);
    expect(buildHistoryDays(from: from, today: today).length, 14);
  });

  test('entries land on their local day; outside range ignored', () {
    final days = buildHistoryDays(
      from: historyFrom(today, 7),
      today: today,
      food: [food(at(29, 8), MealType.breakfast, 300)],
      water: [water(at(29, 9), 16), water(at(28, 9), 8), water(at(10, 9), 99)],
      weights: [weight(at(27, 7), 180)],
      supplements: [supp(at(29, 21), 'Vitamin D')],
    );
    final d29 = days[1], d28 = days[2], d27 = days[3];
    expect(d29.input.counted, isTrue);
    expect(d29.input.totals.calories, 300);
    expect(d29.waterTotal, 16);
    expect(d29.supplements.single.name, 'Vitamin D');
    // Water-only day: listed, not counted ("No data").
    expect(d28.input.counted, isFalse);
    expect(d28.isEmpty, isFalse);
    expect(d28.waterTotal, 8);
    expect(d27.weight!.weight, 180);
    expect(days.fold<double>(0, (a, d) => a + d.waterTotal), 24);
  });

  test('food grouped by meal in MealType order, each oldest first', () {
    final days = buildHistoryDays(
      from: historyFrom(today, 7),
      today: today,
      food: [
        food(at(30, 18), MealType.dinner, 600),
        food(at(30, 12, 30), MealType.lunch, 400),
        food(at(30, 7), MealType.breakfast, 200),
        food(at(30, 12), MealType.lunch, 100),
      ],
    );
    final g = days.first.foodByMeal;
    expect(g.keys.toList(),
        [MealType.breakfast, MealType.lunch, MealType.dinner]);
    expect(g[MealType.lunch]!.map((e) => e.calories), [100, 400]);
  });

  test('G7: pages needed to reach a day', () {
    final t = DateTime(2026, 12, 2);
    expect(historyDaysToReach(t, DateTime(2026, 11, 30), 7), 7); // in range
    expect(historyDaysToReach(t, DateTime(2026, 11, 26), 7), 7); // 7th day
    expect(historyDaysToReach(t, DateTime(2026, 11, 25), 7), 14); // 8th day
    expect(historyDaysToReach(t, DateTime(2026, 11, 4), 7), 35); // 29 days
    expect(historyDaysToReach(t, DateTime(2026, 11, 25), 21), 21); // keep
    expect(historyDaysToReach(t, DateTime(2026, 12, 3), 7), 7); // future
  });
}
