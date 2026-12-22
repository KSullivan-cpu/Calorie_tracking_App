/// Addendum C (C1): the one-line impact shown while the keyboard is open.
/// Pure — unit-tested. Built from the same projected rows as the full panel,
/// so there is no second computation path.
library;

import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';

class ImpactLine {
  /// "+320 kcal → ", led by the day when it isn't today.
  final String lead;

  /// "1,450 / 2,100 kcal", or "1,450 kcal" with no calorie target.
  final String calories;

  /// Projected calories are over the target: [calories] shows red (LG-1).
  final bool caloriesOver;

  /// "62 / 90 g P"; null when protein isn't tracked (CG-3).
  final String? protein;

  /// "⚠ Added sugar over" / "⚠ 2 over"; null when nothing is over.
  final String? flag;

  const ImpactLine({
    required this.lead,
    required this.calories,
    required this.caloriesOver,
    this.protein,
    this.flag,
  });
}

/// Whole number with thousands commas; [signed] adds + / −.
String fmtWhole(double v, {bool signed = false}) {
  final n = v.round();
  final digits = n.abs().toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );
  if (n < 0) return '−$digits';
  return signed ? '+$digits' : digits;
}

/// [rows] = `buildMetricRowsFromTotals(projected, targets)`: tracked metrics
/// only. [dayLabel] = null for today. Over = same rule as the full panel
/// (`MetricBar`): projected above the limit.
ImpactLine buildImpactLine({
  required double changeKcal,
  required DayTotals projected,
  required List<MetricRow> rows,
  String? dayLabel,
}) {
  MetricRow? row(String label) {
    for (final r in rows) {
      if (r.label == label) return r;
    }
    return null;
  }

  bool isOver(MetricRow r) =>
      r.kind == MetricKind.stayUnder && r.consumed > r.target!;

  final cal = row('Calories');
  final protein = row('Protein');
  final over = [
    for (final r in rows)
      if (r.label != 'Calories' && isOver(r)) r.label,
  ];

  return ImpactLine(
    lead:
        '${dayLabel == null ? '' : '$dayLabel · '}'
        '${fmtWhole(changeKcal, signed: true)} kcal → ',
    calories: cal == null
        ? '${fmtWhole(projected.calories)} kcal'
        : '${fmtWhole(cal.consumed)} / ${fmtWhole(cal.target!)} kcal',
    caloriesOver: cal != null && isOver(cal),
    protein: protein == null
        ? null
        : '${fmtWhole(protein.consumed)} / ${fmtWhole(protein.target!)} g P',
    flag: switch (over.length) {
      0 => null,
      1 => '⚠ ${over.first} over',
      _ => '⚠ ${over.length} over',
    },
  );
}
