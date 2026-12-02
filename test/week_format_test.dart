import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/trends/week_data.dart';
import 'package:calorie_tracking_app/features/trends/week_format.dart';

void main() {
  final today = DateTime(2026, 12, 2); // Wed; week of Mon Nov 30

  test('week range spans months / stays compact within a month', () {
    expect(weekRange(DateTime(2026, 11, 30)), 'Nov 30 – Dec 6');
    expect(weekRange(DateTime(2026, 12, 7)), 'Dec 7 – 13');
  });

  test('relative label: this / last / older', () {
    expect(weekRelative(DateTime(2026, 11, 30), today), 'This week');
    expect(weekRelative(DateTime(2026, 11, 23), today), 'Last week');
    expect(weekRelative(DateTime(2026, 11, 16), today), isNull);
  });

  test('chart titles: target vs limit, % of cals unit', () {
    MetricSeries s(String label, MetricKind k, double t, String unit) =>
        MetricSeries(
            label: label, unit: unit, kind: k, target: t, values: const []);
    expect(chartTitle(s('Protein', MetricKind.buildUp, 100, 'g')),
        'Protein · target 100 g');
    expect(chartTitle(s('Calories', MetricKind.stayUnder, 2000, 'kcal')),
        'Calories · limit 2000 kcal');
    expect(chartTitle(s('Carbs', MetricKind.stayUnder, 45, '% of cals')),
        'Carbs · limit 45% of cals');
    expect(chartTitle(s('Fruit', MetricKind.buildUp, 1.5, 'cups')),
        'Fruit · target 1.5 cups');
  });

  test('supplement label shows daily target', () {
    expect(
        supplementLabel(const SupplementRow(
            'Vitamin D', SupplementType.dailyTarget, 2, [], [])),
        'Vitamin D (2/day)');
    expect(
        supplementLabel(
            const SupplementRow('Advil', SupplementType.asNeeded, null, [], [])),
        'Advil');
  });
}
