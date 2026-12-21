/// Fasting display text (Slice 4 FSD §3.2, §3.3 F4). Pure — unit-tested.
library;

import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "8:05 PM".
String fmtClock(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "Mon 8:05 PM".
String fmtDayClock(DateTime t) => '${_wd[t.weekday - 1]} ${fmtClock(t)}';

/// "35 min" / "14 h" / "1 day" / "1 day 14 h" / "2 days 3 h".
String fmtFastDuration(Duration d) {
  final mins = d.inMinutes < 0 ? 0 : d.inMinutes;
  if (mins < 60) return '$mins min';
  final hours = mins ~/ 60;
  final days = hours ~/ 24;
  final h = hours % 24;
  if (days == 0) return '$h h';
  final dayPart = days == 1 ? '1 day' : '$days days';
  return h == 0 ? dayPart : '$dayPart $h h';
}

/// Quick log running line: "Fasting since Mon 8:00 PM · 1 day 14 h".
String fastingSinceLine(DateTime start, DateTime now) =>
    'Fasting since ${fmtDayClock(start)} · '
    '${fmtFastDuration(now.difference(start))}';

/// Today chip (F4): "Fasting · 1 day 14 h".
String fastingChipText(DateTime start, DateTime now) =>
    'Fasting · ${fmtFastDuration(now.difference(start))}';

/// Month line (F5): "2 fasts · 5 days fasting".
String monthFastingLine(MonthFasting m) =>
    '${m.fasts} ${m.fasts == 1 ? 'fast' : 'fasts'} · '
    '${m.days} ${m.days == 1 ? 'day' : 'days'} fasting';

/// Inline picker error text (copy agreed 2026-12-03).
String fastErrorText(FastRuleError e) => switch (e) {
      FastRuleError.future => 'That time is in the future',
      FastRuleError.tooFarBack => 'Pick a time within the last 7 days',
      FastRuleError.endNotAfterStart => 'End must be after the fast started',
      FastRuleError.alreadyRunning => 'A fast is already running',
      FastRuleError.notRunning => 'No fast is running',
      FastRuleError.cannotResume => "That fast can't be resumed",
      FastRuleError.overlaps => 'Those times overlap another fast',
      FastRuleError.startLocked =>
        "This fast started more than 7 days ago — its start can't move",
      FastRuleError.endOnRunning => 'This fast is still running — use End',
    };
