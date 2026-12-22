import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/dashboard/metric_change.dart';
import 'package:flutter_test/flutter_test.dart';

MetricRow _row(
  double consumed,
  double target, {
  String unit = 'g',
  MetricKind kind = MetricKind.buildUp,
}) => MetricRow(
  label: 'x',
  consumed: consumed,
  target: target,
  unit: unit,
  kind: kind,
);

void main() {
  test('increase: line at the old total, new part to its right', () {
    final c = metricChange(_row(60, 120), 30);
    expect(c.changed, isTrue);
    expect(c.line, 0.25);
    expect(c.solid, 0.25);
    expect(c.filled, 0.5);
    expect(c.text, '60 / 120 g (+30)');
  });

  test('decrease: fill stops short of the line, nothing drawn as new', () {
    final c = metricChange(_row(500, 2000, unit: 'kcal'), 1000);
    expect(c.line, 0.5);
    expect(c.solid, 0.25);
    expect(c.filled, 0.25);
    expect(c.text, '500 / 2000 kcal (−500)');
  });

  test('no change: no parentheses', () {
    final c = metricChange(_row(60, 120), 60);
    expect(c.changed, isFalse);
    expect(c.solid, c.filled);
    expect(c.text, '60 / 120 g');
  });

  test('a change too small to show counts as no change', () {
    expect(metricChange(_row(60.04, 120), 60).changed, isFalse);
    expect(
      metricChange(_row(1000.4, 2000, unit: 'kcal'), 1000).changed,
      isFalse,
    );
  });

  test('half cups keep one decimal', () {
    expect(
      metricChange(_row(1, 2, unit: 'cups'), 0.5).text,
      '1 / 2 cups (+0.5)',
    );
  });

  test('percent metrics show points', () {
    final c = metricChange(
      _row(43.25, 50, unit: '% of cals', kind: MetricKind.stayUnder),
      40,
    );
    expect(c.text, startsWith('43.3 / 50 % (+3.'));
  });

  test('past the target: line and fill stop at the edge', () {
    final c = metricChange(_row(150, 100), 120);
    expect(c.line, 1);
    expect(c.solid, 1);
    expect(c.filled, 1);
    expect(c.text, '150 / 100 g (+30)');
  });

  test('first food of the day: line at zero, all new', () {
    final c = metricChange(_row(30, 120), 0);
    expect(c.line, 0);
    expect(c.solid, 0);
    expect(c.filled, 0.25);
  });
}
