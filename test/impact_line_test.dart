import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/entry/impact_line.dart';
import 'package:flutter_test/flutter_test.dart';

MetricRow _under(String label, double consumed, double limit) => MetricRow(
  label: label,
  consumed: consumed,
  target: limit,
  unit: 'g',
  kind: MetricKind.stayUnder,
);

MetricRow _protein(double consumed, double target) => MetricRow(
  label: 'Protein',
  consumed: consumed,
  target: target,
  unit: 'g',
  kind: MetricKind.buildUp,
);

ImpactLine _line(
  List<MetricRow> rows, {
  double change = 320,
  double projected = 1450,
  String? day,
}) => buildImpactLine(
  changeKcal: change,
  projected: DayTotals(calories: projected),
  rows: rows,
  dayLabel: day,
);

void main() {
  test('calories and protein against their targets, nothing over', () {
    final l = _line([_protein(62, 90), _under('Calories', 1450, 2100)]);
    expect(l.lead, '+320 kcal → ');
    expect(l.calories, '1,450 / 2,100 kcal');
    expect(l.caloriesOver, isFalse);
    expect(l.protein, '62 / 90 g P');
    expect(l.flag, isNull);
  });

  test('no calorie target shows the value only; no protein is left out', () {
    final l = _line(const []);
    expect(l.calories, '1,450 kcal');
    expect(l.caloriesOver, isFalse);
    expect(l.protein, isNull);
    expect(l.flag, isNull);
  });

  test('calories over is marked on the figure, not in the flag', () {
    final l = _line([_under('Calories', 2200, 2100)], projected: 2200);
    expect(l.caloriesOver, isTrue);
    expect(l.flag, isNull);
  });

  test('one limit over is named', () {
    final l = _line([
      _under('Added sugar', 14, 12),
      _under('Carbs', 40, 50),
      _under('Calories', 2200, 2100),
    ]);
    expect(l.flag, '⚠ Added sugar over');
  });

  test('two or more limits over are counted', () {
    final l = _line([
      _under('Added sugar', 14, 12),
      _under('Carbs', 55, 50),
      _under('Fats', 30, 35),
    ]);
    expect(l.flag, '⚠ 2 over');
  });

  test('exactly at the limit is not over', () {
    final l = _line([
      _under('Added sugar', 12, 12),
      _under('Calories', 2100, 2100),
    ]);
    expect(l.flag, isNull);
    expect(l.caloriesOver, isFalse);
  });

  test('build-up metrics past their target never flag', () {
    expect(_line([_protein(120, 90)]).flag, isNull);
  });

  test('already over with no change still flags', () {
    final l = _line([_under('Added sugar', 14, 12)], change: 0);
    expect(l.lead, '+0 kcal → ');
    expect(l.flag, '⚠ Added sugar over');
  });

  test('a day other than today leads the line', () {
    expect(_line(const [], day: 'Yesterday').lead, 'Yesterday · +320 kcal → ');
  });

  test('fmtWhole: commas, sign and rounding', () {
    expect(fmtWhole(999.6), '1,000');
    expect(fmtWhole(1234567), '1,234,567');
    expect(fmtWhole(-80, signed: true), '−80');
    expect(fmtWhole(-0.2, signed: true), '+0');
  });
}
