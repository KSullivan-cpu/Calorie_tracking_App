/// Addendum C (C5): old vs new on an impact bar. Pure — unit-tested.
library;

import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';

String _trim(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// Rounded the way the impact panel shows it: whole kcal, else one decimal.
double _shown(double v, String unit) =>
    unit == 'kcal' ? v.roundToDouble() : (v * 10).roundToDouble() / 10;

class MetricChange {
  /// Bar positions, 0–1 of the target (capped at the target).
  final double solid; // unchanged part
  final double filled; // projected total; [solid]..[filled] is new
  final double line; // old total

  /// False = nothing to show (no line, no parentheses).
  final bool changed;

  /// "60 / 110 g (+32)"; no parentheses when unchanged.
  final String text;

  const MetricChange({
    required this.solid,
    required this.filled,
    required this.line,
    required this.changed,
    required this.text,
  });
}

/// [row] = the projected metric; [before] = the same metric without the
/// drafts (or, on an edit, with the entry's saved values).
MetricChange metricChange(MetricRow row, double before) {
  final target = row.target!;
  double frac(double v) => target > 0 ? (v / target).clamp(0.0, 1.0) : 0.0;

  final change = _shown(row.consumed - before, row.unit);
  final changed = change != 0;
  final filled = frac(row.consumed);
  final line = frac(before);

  final unit = row.unit == '% of cals' ? '%' : row.unit;
  final sign = change < 0 ? '−' : '+';
  final suffix = changed ? ' ($sign${_trim(change.abs())})' : '';

  return MetricChange(
    solid: changed && line < filled ? line : filled,
    filled: filled,
    line: line,
    changed: changed,
    text:
        '${_trim(_shown(row.consumed, row.unit))} / '
        '${_trim(_shown(target, row.unit))} $unit$suffix',
  );
}
