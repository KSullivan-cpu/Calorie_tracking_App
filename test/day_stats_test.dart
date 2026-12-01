import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

/// Hand-checked cases for Slice 4 FSD §4.1–§4.3, §4.5.
DateTime d(int m, int day) => DateTime(2026, m, day);
final today = d(11, 30);

PerUserTarget targets({double protein = 100, double? water = 64}) =>
    PerUserTarget(
      id: 't',
      createdAt: d(1, 1),
      updatedAt: d(1, 1),
      userId: 'u',
      version: 1,
      calorieTarget: 2000,
      proteinTarget: protein,
      waterTarget: water,
    );

DayInput day(double cal, double protein, {double water = 0}) => DayInput(
      foodCount: 1,
      totals: DayTotals(calories: cal, proteinG: protein),
      waterOz: water,
    );

FoodEntry food(DateTime at, double kcal, {bool verified = true}) => FoodEntry(
      id: '$at$kcal',
      createdAt: at,
      updatedAt: at,
      userId: 'u',
      version: 1,
      entryTimestamp: at,
      quantity: 1,
      unit: FoodUnit.item,
      calories: kcal,
      proteinG: 0,
      carbsG: 0,
      fatsG: 0,
      fiberG: 0,
      addedSugarG: 0,
      fruitCups: 0,
      veggieCups: 0,
      name: 'x',
      mealType: MealType.lunch,
      isVerified: verified,
    );

WaterEntry water(DateTime at, double oz) => WaterEntry(
      id: '$at$oz',
      createdAt: at,
      updatedAt: at,
      userId: 'u',
      version: 1,
      entryTimestamp: at,
      amount: oz,
    );

void main() {
  test('groupByDay: unverified counts as zero but still counts the day; '
      'water-only day is not counted', () {
    final g = groupByDay(
      [food(DateTime(2026, 11, 28, 8), 500), food(DateTime(2026, 11, 28, 12), 300, verified: false)],
      [water(DateTime(2026, 11, 28, 9), 20), water(DateTime(2026, 11, 29, 9), 10)],
    );
    expect(g[d(11, 28)]!.foodCount, 2);
    expect(g[d(11, 28)]!.counted, isTrue);
    expect(g[d(11, 28)]!.totals.calories, 500);
    expect(g[d(11, 28)]!.waterOz, 20);
    expect(g[d(11, 29)]!.counted, isFalse);
    expect(g[d(11, 29)]!.waterOz, 10);
  });

  test('isMet: build-up at target met; stay-under at limit met, over not', () {
    MetricRow r(double v, double t, MetricKind k) =>
        MetricRow(label: 'x', consumed: v, target: t, unit: '', kind: k);
    expect(isMet(r(100, 100, MetricKind.buildUp)), isTrue);
    expect(isMet(r(99.9, 100, MetricKind.buildUp)), isFalse);
    expect(isMet(r(2000, 2000, MetricKind.stayUnder)), isTrue);
    expect(isMet(r(2001, 2000, MetricKind.stayUnder)), isFalse);
  });

  test('scoreDay: scored = tracked food metrics + water; today in progress; '
      'empty day = no data', () {
    final s = scoreDay(d(11, 24), day(1800, 110, water: 70), targets(), today);
    expect(s.rows.map((r) => r.label), ['Protein', 'Calories', 'Water']);
    expect(s.met, 3);
    expect(s.scorable, isTrue);
    expect(scoreDay(today, day(500, 0), targets(), today).scorable, isFalse);
    final empty = scoreDay(d(11, 26), null, targets(), today);
    expect(empty.counted, isFalse);
    expect(empty.scored, 0);
    // Water untracked → not scored.
    expect(scoreDay(d(11, 24), day(1, 1), targets(water: null), today).scored, 2);
  });

  group('rolling averages (Today: 7 days before today)', () {
    final days = {
      d(11, 22): day(3000, 0), // outside (window = Nov 23..29)
      d(11, 23): day(1800, 0), // inside edge, no water → 0
      d(11, 25): const DayInput(waterOz: 40), // water only → not counted
      d(11, 27): day(2100, 0, water: 64),
      d(11, 30): day(900, 0, water: 10), // today → excluded
    };
    final yesterday = d(11, 29);

    test('calories: counted days only, today excluded', () {
      // (1800 + 2100) / 2 = 1950
      expect(rollingAvg(calorieAvgValues(days, today), yesterday), 1950);
    });

    test('calories: full fasting day excluded → 1 day left → "—"', () {
      expect(
          rollingAvg(
              calorieAvgValues(days, today, fullFastDays: {d(11, 27)}),
              yesterday),
          isNull);
    });

    test('water: counted day with no water = 0; water-only day skipped', () {
      // (0 + 64) / 2 = 32
      expect(rollingAvg(waterAvgValues(days, today), yesterday), 32);
    });

    test('chart point at completed day D includes D', () {
      // Window Nov 21..27 → 3000, 1800, 2100 → 2300
      expect(rollingAvg(calorieAvgValues(days, today), d(11, 27)), 2300);
    });
  });

  group('summarizePeriod (Nov 24 – Nov 30, today Nov 30)', () {
    final days = {
      d(11, 24): day(1800, 110, water: 70), // 3 / 3
      d(11, 25): day(2200, 90, water: 30), // 0 / 3
      // Nov 26: no data
      d(11, 27): day(2000, 80, water: 64), // 2 / 3
      d(11, 28): day(1500, 100), // 2 / 3 (no water)
      // Nov 29: no data (full fasting day in the fasting case)
      d(11, 30): day(500, 0), // today, in progress
    };
    PeriodSummary run({Set<DateTime> fast = const {}, PerUserTarget? t}) =>
        summarizePeriod(
          days: days,
          targets: t ?? targets(),
          from: d(11, 24),
          toExclusive: d(12, 1),
          today: today,
          fullFastDays: fast,
        );
    MetricSummary m(PeriodSummary p, String l) =>
        p.metrics.firstWhere((x) => x.label == l);

    test('composite, best / worst', () {
      final p = run();
      expect(p.days.length, 7);
      expect(p.composite, closeTo(7 / 12, 1e-12));
      expect(p.bestDay, d(11, 24));
      expect(p.worstDay, d(11, 25));
    });

    test('calories: avg, days hit, attainment (% of limit used)', () {
      final c = m(run(), 'Calories');
      expect(c.average, 1875); // 7500 / 4
      expect(c.daysHit, 3);
      expect(c.daysScored, 4);
      expect(c.attainment, closeTo(0.9375, 1e-12)); // (.9+1.1+1+.75)/4
    });

    test('zero-food full fasting day counts 0 kcal in the period average '
        'but is not scored', () {
      final p = run(fast: {d(11, 29)});
      expect(m(p, 'Calories').average, 1500); // 7500 / 5
      expect(m(p, 'Calories').daysScored, 4);
      expect(p.composite, closeTo(7 / 12, 1e-12));
    });

    test('protein + water attainment capped at 100% per day', () {
      final p = run();
      expect(m(p, 'Protein').average, 95);
      expect(m(p, 'Protein').daysHit, 2);
      expect(m(p, 'Protein').attainment, closeTo(0.925, 1e-12));
      expect(m(p, 'Water').average, 41);
      expect(m(p, 'Water').daysHit, 2);
      expect(m(p, 'Water').attainment, closeTo(2.46875 / 4, 1e-12));
    });

    test('changing a target re-scores past days (no target history)', () {
      final p = run(t: targets(protein: 120));
      expect(m(p, 'Protein').daysHit, 0);
      expect(p.composite, closeTo(5 / 12, 1e-12));
    });

    test('ties go to the most recent day', () {
      final p = summarizePeriod(
        days: {d(11, 24): day(1800, 90), d(11, 25): day(1900, 90)},
        targets: targets(water: null),
        from: d(11, 24),
        toExclusive: d(11, 26),
        today: today,
      );
      expect(p.bestDay, d(11, 25));
      expect(p.worstDay, d(11, 25));
    });
  });
}
