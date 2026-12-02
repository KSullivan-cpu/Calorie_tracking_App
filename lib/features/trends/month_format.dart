/// Slice 4 Stage 5d — Month copy (FSD §3.7; decided 2026-12-02). Pure.
library;

import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/trends/month_data.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';

const kDash = '—';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "November 2026".
String monthLabel(DateTime monthStart) =>
    '${_months[monthStart.month - 1]} ${monthStart.year}';

String pct(double v) => '${(v * 100).round()}%';

/// "78% of targets met · 21 days [so far]" / "—".
String monthHeadline(MonthData m) {
  if (m.composite == null) return kDash;
  final days = m.countedDays == 1 ? '1 day' : '${m.countedDays} days';
  return '${pct(m.composite!)} of targets met · $days'
      '${m.isCurrentMonth ? ' so far' : ''}';
}

/// "Best · Tue, Nov 4 · 8 of 9 met".
String pickLine(String label, DayPick p) =>
    '$label · ${fmtReadingDate(p.day)} · ${p.met} of ${p.scored} met';

/// Per-metric table cells: average · days hit · attainment.
String metricAverage(MetricSummary s) {
  if (s.average == null) return kDash;
  return s.unit == '% of cals'
      ? '${fmtNum(s.average!)}% of cals'
      : '${fmtNum(s.average!)} ${s.unit}';
}

String metricDaysHit(MetricSummary s) =>
    s.daysScored == 0 ? kDash : '${s.daysHit} / ${s.daysScored}';

/// Build-up: % reached (capped). Stay-under: % of limit used.
String metricAttainment(MetricSummary s) {
  if (s.attainment == null) return kDash;
  return s.kind == MetricKind.buildUp
      ? pct(s.attainment!)
      : '${pct(s.attainment!)} of limit';
}

/// "−2.4 lbs" / "+1.0 lbs" / "0.0 lbs".
String signedLbs(double v) {
  final r = double.parse(v.toStringAsFixed(1));
  if (r == 0) return '0.0 lbs';
  return '${r > 0 ? '+' : '−'}${fmtLbs(r.abs())} lbs';
}

/// "Vitamin D (2/day) · 18 / 21 days (86%)" / "Advil · 4 taken".
String supplementMonthLine(MonthSupplement s) {
  if (s.type == SupplementType.dailyTarget) {
    final label = s.dailyTargetCount == null
        ? s.name
        : '${s.name} (${s.dailyTargetCount}/day)';
    if (s.compliance == null) return '$label · $kDash';
    return '$label · ${s.daysReached} / ${s.countedDays} days'
        ' (${pct(s.compliance!)})';
  }
  return '${s.name} · ${s.takings} taken';
}
