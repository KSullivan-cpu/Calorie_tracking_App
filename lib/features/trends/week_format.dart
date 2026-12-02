/// Slice 4 Stage 5b — Week copy (FSD §3.6). Pure for unit tests.
library;

import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/trends/week_data.dart';

const _mo = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Column initials Mon..Sun.
const kWeekdayInitials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// "Nov 30 – Dec 6" / "Dec 7 – 13".
String weekRange(DateTime weekStart) {
  final s = dayOf(weekStart), e = addDays(s, kWeekDays - 1);
  final end = s.month == e.month ? '${e.day}' : '${_mo[e.month - 1]} ${e.day}';
  return '${_mo[s.month - 1]} ${s.day} – $end';
}

/// "This week" / "Last week" / null for older weeks.
String? weekRelative(DateTime weekStart, DateTime today) {
  final cur = weekStartOf(today);
  if (dayOf(weekStart) == cur) return 'This week';
  if (dayOf(weekStart) == addDays(cur, -kWeekDays)) return 'Last week';
  return null;
}

/// Chart title line: "Protein · target 100 g" / "Calories · limit 2000 kcal".
String chartTitle(MetricSeries s) {
  final word = s.kind == MetricKind.buildUp ? 'target' : 'limit';
  final unit = s.unit == '% of cals' ? '% of cals' : s.unit;
  final sep = s.unit == '% of cals' ? '' : ' ';
  return '${s.label} · $word ${fmtNum(s.target)}$sep$unit';
}

/// Supplement row label: "Vitamin D (2/day)" for daily-target, else name.
String supplementLabel(SupplementRow r) =>
    r.type == SupplementType.dailyTarget && r.dailyTargetCount != null
        ? '${r.name} (${r.dailyTargetCount}/day)'
        : r.name;
