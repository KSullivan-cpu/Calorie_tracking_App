import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/trends/month_data.dart';
import 'package:calorie_tracking_app/features/trends/month_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

/// Hand-checked cases for Slice 4 FSD §3.7 (Stage 5d).
DateTime d(int m, int day) => DateTime(2026, m, day);
final today = d(11, 10); // current month = November, 9 completed days

PerUserTarget targets() => PerUserTarget(
      id: 't',
      createdAt: d(1, 1),
      updatedAt: d(1, 1),
      userId: 'u',
      version: 1,
      calorieTarget: 2000,
      proteinTarget: 100,
      weightTarget: 150,
    );

DayInput day(double cal, double protein) => DayInput(
      foodCount: 1,
      totals: DayTotals(calories: cal, proteinG: protein),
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

MonthData build({
  DateTime? month,
  Map<DateTime, DayInput> days = const {},
  List<WeightPoint> weights = const [],
  List<SupplementTaking> supps = const [],
  List<TrackedSupplement> active = const [],
  Set<DateTime> fullFast = const {},
}) =>
    buildMonth(
      monthStart: month ?? d(11, 1),
      days: days,
      targets: targets(),
      weights: weights,
      supplements: supps,
      activeSupplements: active,
      today: today,
      fullFastDays: fullFast,
    );

void main() {
  test('month anchors', () {
    expect(monthStartOf(d(11, 30)), d(11, 1));
    expect(addMonths(d(12, 1), 1), DateTime(2027, 1, 1));
    expect(addMonths(d(1, 1), -1), DateTime(2025, 12, 1));
    expect(monthLabel(d(11, 1)), 'November 2026');
  });

  test('composite, best / worst, today excluded', () {
    final m = build(days: {
      d(11, 2): day(1800, 120), // 2 of 2
      d(11, 3): day(2200, 80), // 0 of 2
      d(11, 4): day(1900, 90), // 1 of 2 (calories)
      d(11, 10): day(100, 0), // today → excluded
    });
    expect(m.countedDays, 3);
    expect(m.composite, 3 / 6);
    expect(m.best!.day, d(11, 2));
    expect(m.worst!.day, d(11, 3));
    expect(m.isCurrentMonth, isTrue);
    expect(monthHeadline(m), '50% of targets met · 3 days so far');
    expect(pickLine('Best', m.best!), 'Best · Mon, Nov 2 · 2 of 2 met');
  });

  test('one scored day → best only; empty month → dashes', () {
    final one = build(days: {d(11, 2): day(1800, 120)});
    expect(one.best!.day, d(11, 2));
    expect(one.worst, isNull);

    final empty = build();
    expect(empty.composite, isNull);
    expect(empty.best, isNull);
    expect(monthHeadline(empty), kDash);
    expect(empty.metrics.map((s) => s.label), ['Protein', 'Calories']);
    final p = empty.metrics.first;
    expect([metricAverage(p), metricDaysHit(p), metricAttainment(p)],
        [kDash, kDash, kDash]);
  });

  test('past month: no "so far"; table cells', () {
    final m = build(month: d(10, 1), days: {
      d(10, 5): day(1800, 120),
      d(10, 6): day(2200, 80),
    });
    expect(m.isCurrentMonth, isFalse);
    expect(monthHeadline(m), '50% of targets met · 2 days');
    final protein = m.metrics.firstWhere((s) => s.label == 'Protein');
    expect(metricAverage(protein), '100 g');
    expect(metricDaysHit(protein), '1 / 2');
    expect(metricAttainment(protein), '90%'); // (100% capped + 80%) / 2
    final cal = m.metrics.firstWhere((s) => s.label == 'Calories');
    expect(metricAverage(cal), '2000 kcal');
    expect(metricAttainment(cal), '100% of limit'); // (90% + 110%) / 2
  });

  test('zero-food full fasting day at 0 kcal in calorie average', () {
    final m = build(fullFast: {d(11, 3)}, days: {
      d(11, 2): day(2000, 100),
    });
    final cal = m.metrics.firstWhere((s) => s.label == 'Calories');
    expect(cal.average, 1000); // (2000 + 0) / 2
    expect(m.countedDays, 1); // scoring unchanged
  });

  test('weight block: in-month readings incl. today', () {
    final m = build(weights: [
      WeightPoint(d(10, 30), 165), // previous month — ignored
      WeightPoint(d(11, 2), 162),
      WeightPoint(d(11, 6), 160.5),
      WeightPoint(d(11, 10), 159.5), // today
    ]);
    expect(m.weight.first!.lbs, 162);
    expect(m.weight.last!.lbs, 159.5);
    expect(m.weight.net, -2.5);
    expect(m.weight.average, closeTo(160.67, 0.01));
    expect(signedLbs(m.weight.net!), '−2.5 lbs');
    expect(signedLbs(1), '+1.0 lbs');
    expect(m.weight.target, 150);
    expect(build().weight.isEmpty, isTrue);
  });

  test('supplements: compliance over counted days; as-needed count', () {
    final vitD = sup('Vitamin D', SupplementType.dailyTarget, target: 2);
    final advil = sup('Advil', SupplementType.asNeeded);
    final m = build(
      active: [vitD, advil],
      days: {
        d(11, 2): day(2000, 100),
        d(11, 3): day(2000, 100),
        d(11, 4): day(2000, 100),
      },
      supps: [
        take(d(11, 2).add(const Duration(hours: 8)), vitD),
        take(d(11, 2).add(const Duration(hours: 20)), vitD), // reached
        take(d(11, 3).add(const Duration(hours: 8)), vitD), // short
        take(d(11, 5).add(const Duration(hours: 8)), vitD),
        take(d(11, 5).add(const Duration(hours: 9)), vitD), // uncounted day
        take(d(11, 3).add(const Duration(hours: 9)), advil),
        take(d(11, 7).add(const Duration(hours: 9)), advil),
        take(d(11, 10).add(const Duration(hours: 9)), advil), // today
      ],
    );
    expect(m.supplements.map((s) => s.name), ['Advil', 'Vitamin D']);
    final v = m.supplements[1];
    expect(v.daysReached, 1);
    expect(v.countedDays, 3);
    expect(supplementMonthLine(v), 'Vitamin D (2/day) · 1 / 3 days (33%)');
    expect(supplementMonthLine(m.supplements[0]), 'Advil · 2 taken');
  });
}
