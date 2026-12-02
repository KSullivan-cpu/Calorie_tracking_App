/// Slice 4 FSD §3.7 (T3) — Trends Month data. Pure, built on
/// summarizePeriod (day_stats.dart) so the rules match Week / History.
/// Stage 5d. Decided 2026-12-02: one best/worst when they're the same day;
/// weight chart = readings + target (no 7-day avg, MARD §5.4.4).
library;

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

DateTime monthStartOf(DateTime day) => DateTime(day.year, day.month, 1);

/// [monthStart] shifted by [n] months.
DateTime addMonths(DateTime monthStart, int n) =>
    DateTime(monthStart.year, monthStart.month + n, 1);

/// Best or worst day with its score.
class DayPick {
  final DateTime day;
  final int met;
  final int scored;
  const DayPick(this.day, this.met, this.scored);
}

class WeightBlock {
  /// Readings in the month (incl. today), oldest first.
  final List<WeightPoint> readings;
  final double? target;
  const WeightBlock(this.readings, this.target);

  bool get isEmpty => readings.isEmpty;
  WeightPoint? get first => readings.isEmpty ? null : readings.first;
  WeightPoint? get last => readings.isEmpty ? null : readings.last;

  /// last − first; null with fewer than 2 readings.
  double? get net =>
      readings.length < 2 ? null : readings.last.lbs - readings.first.lbs;

  double? get average => readings.isEmpty
      ? null
      : readings.map((r) => r.lbs).reduce((a, b) => a + b) / readings.length;
}

class MonthSupplement {
  final String name;
  final SupplementType type;
  final int? dailyTargetCount;

  /// Daily-target: counted completed days the count reached the target.
  final int daysReached;

  /// Daily-target denominator: counted completed days.
  final int countedDays;

  /// As-needed: takings on completed days this month.
  final int takings;

  const MonthSupplement({
    required this.name,
    required this.type,
    required this.dailyTargetCount,
    required this.daysReached,
    required this.countedDays,
    required this.takings,
  });

  /// Daily-target compliance; null with no counted days.
  double? get compliance =>
      countedDays == 0 ? null : daysReached / countedDays;
}

class MonthData {
  final DateTime monthStart;
  final bool isCurrentMonth;

  /// Completed counted days (≥ 1 food entry, today excluded — T6).
  final int countedDays;

  /// Null = "—".
  final double? composite;
  final DayPick? best;

  /// Null when none, or the same day as [best].
  final DayPick? worst;

  final List<MetricSummary> metrics;
  final WeightBlock weight;
  final List<MonthSupplement> supplements;

  const MonthData({
    required this.monthStart,
    required this.isCurrentMonth,
    required this.countedDays,
    required this.composite,
    required this.best,
    required this.worst,
    required this.metrics,
    required this.weight,
    required this.supplements,
  });
}

/// Build the Month view. [days] / [supplements] / [weights] cover the month.
MonthData buildMonth({
  required DateTime monthStart,
  required Map<DateTime, DayInput> days,
  required PerUserTarget? targets,
  required List<WeightPoint> weights,
  required List<SupplementTaking> supplements,
  required List<TrackedSupplement> activeSupplements,
  required DateTime today,
  Set<DateTime> fullFastDays = const {},
}) {
  final start = monthStartOf(monthStart);
  final end = addMonths(start, 1);
  final t0 = dayOf(today);

  final summary = summarizePeriod(
    days: days,
    targets: targets,
    from: start,
    toExclusive: end,
    today: t0,
    fullFastDays: fullFastDays,
  );

  // Completed counted days (future days are uncounted, today in progress).
  final completed = summary.days
      .where((s) => s.counted && !s.inProgress)
      .map((s) => s.day)
      .toSet();

  DayPick? pick(DateTime? d) {
    if (d == null) return null;
    final s = summary.days.firstWhere((s) => s.day == d);
    return DayPick(d, s.met, s.scored);
  }

  final best = pick(summary.bestDay);
  final worst =
      summary.worstDay == summary.bestDay ? null : pick(summary.worstDay);

  // Weight: readings inside the month, incl. today.
  final readings = [
    for (final w in weights)
      if (!localDay(w.at).isBefore(start) && localDay(w.at).isBefore(end)) w,
  ]..sort((a, b) => a.at.compareTo(b.at));

  // Supplements: active + any taken this month (incl. deleted), A–Z.
  final info = <String, (String, SupplementType, int?)>{
    for (final s in activeSupplements)
      s.id: (s.name, s.type, s.dailyTargetCount),
  };
  final perDay = <String, Map<DateTime, int>>{};
  for (final tk in supplements) {
    final d = dayOf(tk.entry.entryTimestamp);
    if (d.isBefore(start) || !d.isBefore(end)) continue;
    final id = tk.entry.supplementId;
    info.putIfAbsent(
        id,
        () => (
              tk.name,
              tk.supplement?.type ?? SupplementType.asNeeded,
              tk.supplement?.dailyTargetCount,
            ));
    final m = perDay[id] ??= {};
    m[d] = (m[d] ?? 0) + 1;
  }
  final ids = info.keys.toList()
    ..sort((a, b) =>
        info[a]!.$1.toLowerCase().compareTo(info[b]!.$1.toLowerCase()));
  final supps = <MonthSupplement>[
    for (final id in ids)
      () {
        final (name, type, target) = info[id]!;
        final counts = perDay[id] ?? const {};
        final need = target ?? 1;
        return MonthSupplement(
          name: name,
          type: type,
          dailyTargetCount: target,
          daysReached: completed.where((d) => (counts[d] ?? 0) >= need).length,
          countedDays: completed.length,
          takings: [
            for (final e in counts.entries)
              if (e.key.isBefore(t0)) e.value,
          ].fold(0, (a, b) => a + b),
        );
      }(),
  ];

  return MonthData(
    monthStart: start,
    isCurrentMonth: start == monthStartOf(t0),
    countedDays: completed.length,
    composite: summary.composite,
    best: best,
    worst: worst,
    metrics: _withEmptyRows(summary.metrics, targets),
    weight: WeightBlock(readings, targets?.weightTarget),
    supplements: supps,
  );
}

/// One row per scored metric (§4.1), in scorecard order — metrics with no
/// completed counted days get an empty row so the table shows "—".
List<MetricSummary> _withEmptyRows(
    List<MetricSummary> found, PerUserTarget? targets) {
  final byLabel = {for (final m in found) m.label: m};
  return [
    for (final r in scoredRows(const DayInput(), targets))
      byLabel[r.label] ??
          MetricSummary(
            label: r.label,
            kind: r.kind,
            unit: r.unit,
            average: null,
            daysHit: 0,
            daysScored: 0,
            attainment: null,
          ),
  ];
}
