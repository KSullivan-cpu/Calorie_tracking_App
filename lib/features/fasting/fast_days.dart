/// Fast-day computation (Slice 4 FSD §4.5, F5–F6). Pure — feeds the hooks
/// already in day_stats / week_data / month_data, which take sets of local
/// day starts. Day bucket = local midnight; calendar stepping is DST-safe.
library;

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

/// One fast as a half-open interval [start, end); end null = running.
class FastSpan {
  final DateTime start;
  final DateTime? end;

  /// Row id (History's pending-backup marker); null in pure tests.
  final String? id;
  const FastSpan(this.start, this.end, {this.id});

  bool get running => end == null;

  /// Effective end: a running fast runs through [now] (§4.5).
  DateTime endAt(DateTime now) => end ?? now;
}

List<FastSpan> spansOf(Iterable<FastPeriod> rows) =>
    [for (final r in rows) FastSpan(r.entryTimestamp, r.endTimestamp, id: r.id)];

/// Local days any part of [start, end) falls inside (F4 tag / shading /
/// header mark). An end exactly at midnight doesn't touch the next day.
Set<DateTime> fastDays(Iterable<FastSpan> spans, DateTime now) {
  final out = <DateTime>{};
  for (final s in spans) {
    final end = s.endAt(now);
    if (!end.isAfter(s.start)) continue;
    // Last touched day: the day of the last instant before `end`.
    final lastDay =
        end == dayOf(end) ? addDays(dayOf(end), -1) : dayOf(end);
    for (var d = dayOf(s.start); !d.isAfter(lastDay); d = addDays(d, 1)) {
      out.add(d);
    }
  }
  return out;
}

/// Local days entirely inside a fast, midnight to midnight (§4.5). Start and
/// end days are partial; today is never full while a fast is running.
Set<DateTime> fullFastDays(Iterable<FastSpan> spans, DateTime now) {
  final out = <DateTime>{};
  for (final s in spans) {
    final end = s.endAt(now);
    for (var d = dayOf(s.start); !d.isAfter(dayOf(end)); d = addDays(d, 1)) {
      if (!d.isBefore(s.start) && !addDays(d, 1).isAfter(end)) out.add(d);
    }
  }
  return out;
}

/// Month fasting line (F5, G5): "N fasts · M days fasting".
class MonthFasting {
  /// Fasts that STARTED in the month.
  final int fasts;

  /// Calendar days in the month any fast overlaps (partial days count;
  /// a running fast counts through today).
  final int days;

  const MonthFasting(this.fasts, this.days);

  bool get isEmpty => fasts == 0 && days == 0;
}

MonthFasting monthFasting(
    Iterable<FastSpan> spans, DateTime monthStart, DateTime now) {
  final start = DateTime(monthStart.year, monthStart.month, 1);
  final end = DateTime(monthStart.year, monthStart.month + 1, 1);
  bool inMonth(DateTime d) => !d.isBefore(start) && d.isBefore(end);
  return MonthFasting(
    spans.where((s) => inMonth(dayOf(s.start))).length,
    fastDays(spans, now).where(inMonth).length,
  );
}
