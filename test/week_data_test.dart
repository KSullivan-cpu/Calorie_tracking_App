import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/trends/week_data.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

/// Hand-checked cases for Slice 4 FSD §3.6 (Stage 5a).
/// Week of Mon 2026-11-30 .. Sun 2026-12-06; today = Wed 2026-12-02.
DateTime d(int m, int day) => DateTime(2026, m, day);
final monday = d(11, 30);
final today = d(12, 2);

PerUserTarget targets({double? water = 64, double? weight}) =>
    PerUserTarget(
      id: 't',
      createdAt: d(1, 1),
      updatedAt: d(1, 1),
      userId: 'u',
      version: 1,
      calorieTarget: 2000,
      proteinTarget: 100,
      waterTarget: water,
      weightTarget: weight,
    );

DayInput day(double cal, double protein, {double water = 0}) => DayInput(
      foodCount: 1,
      totals: DayTotals(calories: cal, proteinG: protein),
      waterOz: water,
    );

TrackedSupplement sup(String id, SupplementType type, {int? target}) =>
    TrackedSupplement(
      id: id,
      createdAt: d(1, 1),
      updatedAt: d(1, 1),
      userId: 'u',
      version: 1,
      name: id,
      type: type,
      dailyTargetCount: target,
    );

SupplementTaking take(DateTime at, TrackedSupplement s) => SupplementTaking(
      SupplementEntry(
        id: '$at${s.id}',
        createdAt: at,
        updatedAt: at,
        userId: 'u',
        version: 1,
        entryTimestamp: at,
        supplementId: s.id,
      ),
      s.name,
      supplement: s,
    );

WeekData build({
  Map<DateTime, DayInput> days = const {},
  PerUserTarget? t,
  List<WeightPoint> weights = const [],
  List<SupplementTaking> supps = const [],
  List<TrackedSupplement> active = const [],
  Set<DateTime> fullFast = const {},
}) =>
    buildWeek(
      weekStart: monday,
      days: days,
      targets: t,
      weights: weights,
      supplements: supps,
      activeSupplements: active,
      today: today,
      fullFastDays: fullFast,
    );

void main() {
  test('week anchor: Monday start, read 6 days earlier', () {
    expect(weekStartOf(d(12, 2)), monday); // Wed
    expect(weekStartOf(d(11, 30)), monday); // Mon itself
    expect(weekStartOf(d(12, 6)), monday); // Sun
    expect(weekStartOf(d(12, 7)), d(12, 7)); // next Mon
    expect(weekReadFrom(monday), d(11, 24));
  });

  test('scorecard cells: met / missed / no data / in progress / future', () {
    final w = build(t: targets(water: null), days: {
      d(11, 30): day(1800, 120), // cal met (≤), protein met
      d(12, 1): day(2200, 80), // both missed
      // Tue... Mon/Tue only; Wed (today) logged → in progress
      d(12, 2): day(500, 10),
    });
    expect(w.scorecard.map((r) => r.label), ['Protein', 'Calories']);
    final protein = w.scorecard.first.cells;
    expect(protein, [
      CellState.met,
      CellState.missed,
      CellState.inProgress,
      CellState.future,
      CellState.future,
      CellState.future,
      CellState.future,
    ]);
    expect(w.isCurrentWeek, isTrue);
    expect(w.days.length, 7);
  });

  test('uncounted past day = no data; no targets = empty scorecard', () {
    final w = build(t: targets(), days: {
      d(11, 30): const DayInput(waterOz: 40), // water only → not counted
    });
    expect(w.scorecard.firstWhere((r) => r.label == 'Water').cells.first,
        CellState.noData);
    expect(build(t: null).scorecard, isEmpty);
    expect(build(t: null).charts, isEmpty);
  });

  test('calorie average line uses days before Monday', () {
    final w = build(t: targets(), days: {
      d(11, 28): day(1000, 0), // Sat before
      d(11, 29): day(2000, 0), // Sun before
      d(11, 30): day(3000, 0), // Mon
    });
    final cal = w.charts.firstWhere((c) => c.label == 'Calories');
    expect(cal.values.take(3), [3000, null, null]); // Tue no data; Wed today
    expect(cal.average![0], 2000); // (1000+2000+3000)/3
    expect(cal.average![1], 2000); // Tue: same window, no new day
    expect(cal.average![2], isNull); // today excluded
    expect(cal.average![3], isNull); // future
    expect(w.charts.firstWhere((c) => c.label == 'Protein').average, isNull);
  });

  test('average below 2 days = null; water counted day with none = 0', () {
    final w = build(t: targets(), days: {
      d(11, 29): day(2000, 0, water: 60),
      d(11, 30): day(2000, 0), // counted, no water → 0
    });
    final water = w.charts.firstWhere((c) => c.label == 'Water');
    expect(water.values[0], 0);
    expect(water.average![0], 30); // (60 + 0) / 2

    final one = build(t: targets(), days: {d(11, 30): day(2000, 0)});
    expect(one.charts.firstWhere((c) => c.label == 'Calories').average![0],
        isNull);
  });

  test('zero-food full fasting day = 0 kcal on calorie chart only', () {
    final w = build(t: targets(), fullFast: {d(12, 1)}, days: {
      d(11, 30): day(2000, 50),
    });
    expect(w.charts.firstWhere((c) => c.label == 'Calories').values[1], 0);
    expect(w.charts.firstWhere((c) => c.label == 'Protein').values[1], isNull);
    // Scoring unchanged: still no data.
    expect(w.scorecard.firstWhere((r) => r.label == 'Calories').cells[1],
        CellState.noData);
  });

  test('weight: gaps, average incl. today, future blank', () {
    final w = build(t: targets(weight: 150), weights: [
      WeightPoint(d(11, 27).add(const Duration(hours: 7)), 160),
      WeightPoint(d(11, 30).add(const Duration(hours: 7)), 158),
      WeightPoint(d(12, 2).add(const Duration(hours: 7)), 156),
    ]);
    expect(w.weight.readings, [158, null, 156, null, null, null, null]);
    expect(w.weight.average[0], 159); // 11/27 + 11/30
    expect(w.weight.average[2], 158); // 160, 158, 156 incl. today
    expect(w.weight.average[3], isNull);
    expect(w.weight.target, 150);
    expect(w.weight.hasReadings, isTrue);
  });

  test('supplements: daily target needs count, as-needed any, deleted shown',
      () {
    final daily = sup('Vit D', SupplementType.dailyTarget, target: 2);
    final asNeeded = sup('Advil', SupplementType.asNeeded);
    final gone = sup('Zinc', SupplementType.asNeeded); // deleted, not active
    final w = build(
      t: targets(),
      days: {d(11, 30): day(2000, 0), d(12, 1): day(2000, 0)},
      active: [daily, asNeeded],
      supps: [
        take(d(11, 30).add(const Duration(hours: 8)), daily),
        take(d(11, 30).add(const Duration(hours: 20)), daily), // 2 → met
        take(d(12, 1).add(const Duration(hours: 8)), daily), // 1 → missed
        take(d(12, 1).add(const Duration(hours: 9)), gone),
        take(d(12, 2).add(const Duration(hours: 9)), asNeeded), // today
      ],
    );
    expect(w.supplements.map((s) => s.name), ['Advil', 'Vit D', 'Zinc']);
    final vitD = w.supplements[1];
    expect(vitD.counts.take(3), [2, 1, 0]);
    expect(vitD.cells.take(4), [
      CellState.met,
      CellState.missed,
      CellState.inProgress,
      CellState.future,
    ]);
    final advil = w.supplements[0];
    expect(advil.cells.take(3),
        [CellState.noData, CellState.noData, CellState.met]);
    expect(w.supplements[2].cells[1], CellState.met);
  });

  test('supplement cell on an uncounted past day = no data unless met', () {
    expect(
        supplementCell(
            type: SupplementType.asNeeded,
            dailyTargetCount: null,
            count: 0,
            counted: false,
            isToday: false,
            isFuture: false),
        CellState.noData);
    expect(
        supplementCell(
            type: SupplementType.asNeeded,
            dailyTargetCount: null,
            count: 1,
            counted: false,
            isToday: false,
            isFuture: false),
        CellState.met);
  });

  test('past week is not current', () {
    final w = buildWeek(
      weekStart: d(11, 23),
      days: const {},
      targets: null,
      weights: const [],
      supplements: const [],
      activeSupplements: const [],
      today: today,
    );
    expect(w.isCurrentWeek, isFalse);
    expect(w.scorecard, isEmpty);
  });
}
