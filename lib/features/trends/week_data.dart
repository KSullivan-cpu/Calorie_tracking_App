/// Slice 4 FSD §3.6 (T1–T2) — Trends Week data. Pure: built from the same
/// per-day inputs and rules as Today / History (day_stats.dart) so the
/// scorecard, charts and supplement grid can be unit-tested.
/// Stage 5a. Decided 2026-12-01: 7 columns always (future days blank);
/// supplements = active + any taken that week (incl. deleted); daily-target
/// supplement cell met only when the count reaches the target.
library;

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

const int kWeekDays = 7;

/// Monday of [day]'s week (Mon–Sun, MARD §5.1).
DateTime weekStartOf(DateTime day) =>
    addDays(dayOf(day), -(dayOf(day).weekday - DateTime.monday));

/// First day to read for a week: 6 days before Monday, so the rolling-
/// average line at Monday has its full 7-day window (§4.3).
DateTime weekReadFrom(DateTime weekStart) =>
    addDays(weekStart, -(kAvgWindowDays - 1));

/// One scorecard / grid cell.
enum CellState { met, missed, noData, inProgress, future }

class ScorecardRow {
  final String label;
  final List<CellState> cells; // Mon..Sun
  const ScorecardRow(this.label, this.cells);
}

/// One stacked chart (§3.6): daily values + target / limit line, and a
/// rolling-average line for calories and water.
class MetricSeries {
  final String label;
  final String unit;
  final MetricKind kind;

  /// Target (build-up) or limit (stay-under).
  final double target;

  /// Mon..Sun. Null = no data or future. Today = so far. A zero-food full
  /// fasting day (completed) = 0 kcal on the calorie chart (§4.5).
  final List<double?> values;

  /// Mon..Sun rolling average, completed days only; null = "—" / none.
  /// Null list = this metric has no average line.
  final List<double?>? average;

  const MetricSeries({
    required this.label,
    required this.unit,
    required this.kind,
    required this.target,
    required this.values,
    this.average,
  });
}

class WeightSeries {
  /// Mon..Sun reading (≤ 1 per day); null = gap.
  final List<double?> readings;

  /// Mon..Sun 7-day average (includes today, §4.3); future = null.
  final List<double?> average;

  final double? target;

  const WeightSeries(this.readings, this.average, this.target);

  bool get hasReadings => readings.any((r) => r != null);
}

class SupplementRow {
  final String name;
  final SupplementType type;
  final int? dailyTargetCount;

  /// Mon..Sun takings count.
  final List<int> counts;
  final List<CellState> cells;

  const SupplementRow(
      this.name, this.type, this.dailyTargetCount, this.counts, this.cells);
}

class WeekData {
  final DateTime weekStart;

  /// Mon..Sun.
  final List<DateTime> days;

  /// Rows = scored metrics (§4.1). Empty → "No targets set".
  final List<ScorecardRow> scorecard;

  /// One per tracked metric, in scorecard order.
  final List<MetricSeries> charts;

  final WeightSeries weight;
  final List<SupplementRow> supplements;

  /// Mon..Sun: a fast overlaps the day (F4 header mark / shading).
  /// All false until Stage 6.
  final List<bool> fasting;

  /// › disabled on the current week.
  final bool isCurrentWeek;

  const WeekData({
    required this.weekStart,
    required this.days,
    required this.scorecard,
    required this.charts,
    required this.weight,
    required this.supplements,
    required this.fasting,
    required this.isCurrentWeek,
  });
}

/// Supplement cell (decided 2026-12-01, option b):
/// - met: daily-target count ≥ target; as-needed ≥ 1 taking (any day).
/// - as-needed, not taken → blank (no data): not taking it isn't a miss.
/// - daily-target, short: future → future, today → in progress, past
///   counted day → missed, past uncounted day → no data (matches Month's
///   counted-day denominator).
CellState supplementCell({
  required SupplementType type,
  required int? dailyTargetCount,
  required int count,
  required bool counted,
  required bool isToday,
  required bool isFuture,
}) {
  if (isFuture) return CellState.future;
  final need =
      type == SupplementType.dailyTarget ? (dailyTargetCount ?? 1) : 1;
  if (count >= need) return CellState.met;
  if (type == SupplementType.asNeeded) return CellState.noData;
  if (isToday) return CellState.inProgress;
  return counted ? CellState.missed : CellState.noData;
}

/// Build the Week view for the week starting [weekStart] (a Monday).
/// [days] should cover [weekReadFrom(weekStart), weekStart + 7) so the
/// rolling-average lines have their window. [weights] likewise.
/// [supplements] = takings in the week; [activeSupplements] = current list.
WeekData buildWeek({
  required DateTime weekStart,
  required Map<DateTime, DayInput> days,
  required PerUserTarget? targets,
  required List<WeightPoint> weights,
  required List<SupplementTaking> supplements,
  required List<TrackedSupplement> activeSupplements,
  required DateTime today,
  Set<DateTime> fullFastDays = const {},
  Set<DateTime> fastDays = const {},
}) {
  final start = dayOf(weekStart);
  final t0 = dayOf(today);
  final cols = [for (var i = 0; i < kWeekDays; i++) addDays(start, i)];
  bool isFuture(DateTime d) => d.isAfter(t0);
  bool isToday(DateTime d) => d == t0;

  // --- Scorecard -----------------------------------------------------------
  // Rows follow the targets, not the data: same metrics every day.
  final labels = scoredRows(const DayInput(), targets);
  final scores = [for (final d in cols) scoreDay(d, days[d], targets, t0)];

  final scorecard = <ScorecardRow>[
    for (final proto in labels)
      ScorecardRow(proto.label, [
        for (var i = 0; i < kWeekDays; i++)
          () {
            final s = scores[i];
            if (isFuture(cols[i])) return CellState.future;
            if (!s.counted) return CellState.noData;
            if (s.inProgress) return CellState.inProgress;
            final row = s.rows.firstWhere((r) => r.label == proto.label);
            return isMet(row) ? CellState.met : CellState.missed;
          }(),
      ]),
  ];

  // --- Metric charts -------------------------------------------------------
  final calAvg = calorieAvgValues(days, t0, fullFastDays: fullFastDays);
  final waterAvg = waterAvgValues(days, t0);

  List<double?> averageLine(Map<DateTime, double> values) => [
        for (final d in cols)
          isFuture(d) || isToday(d) ? null : rollingAvg(values, d),
      ];

  final charts = <MetricSeries>[
    for (final proto in labels)
      MetricSeries(
        label: proto.label,
        unit: proto.unit,
        kind: proto.kind,
        target: proto.target!,
        values: [
          for (var i = 0; i < kWeekDays; i++)
            () {
              final d = cols[i];
              if (isFuture(d)) return null;
              final s = scores[i];
              if (s.counted) {
                return scoredRows(days[d]!, targets)
                    .firstWhere((r) => r.label == proto.label)
                    .consumed;
              }
              // §4.5: zero-food full fasting day shows 0 kcal.
              if (proto.label == 'Calories' &&
                  !isToday(d) &&
                  fullFastDays.contains(d)) {
                return 0.0;
              }
              return null;
            }(),
        ],
        average: switch (proto.label) {
          'Calories' => averageLine(calAvg),
          'Water' => averageLine(waterAvg),
          _ => null,
        },
      ),
  ];

  // --- Weight --------------------------------------------------------------
  final byDay = <DateTime, double>{
    for (final w in weights) localDay(w.at): w.lbs,
  };
  final weight = WeightSeries(
    [for (final d in cols) isFuture(d) ? null : byDay[d]],
    [for (final d in cols) isFuture(d) ? null : weightAvgEndingOn(weights, d)],
    targets?.weightTarget,
  );

  // --- Supplements ---------------------------------------------------------
  // Active supplements + any taken this week (incl. soft-deleted), A–Z.
  final rowsById = <String, (String, SupplementType, int?)>{
    for (final s in activeSupplements)
      s.id: (s.name, s.type, s.dailyTargetCount),
  };
  final counts = <String, List<int>>{};
  for (final tk in supplements) {
    final d = dayOf(tk.entry.entryTimestamp);
    final i = cols.indexOf(d);
    if (i < 0) continue;
    final id = tk.entry.supplementId;
    rowsById.putIfAbsent(
        id,
        () => (
              tk.name,
              tk.supplement?.type ?? SupplementType.asNeeded,
              tk.supplement?.dailyTargetCount,
            ));
    (counts[id] ??= List.filled(kWeekDays, 0))[i]++;
  }
  final ids = rowsById.keys.toList()
    ..sort((a, b) => rowsById[a]!
        .$1
        .toLowerCase()
        .compareTo(rowsById[b]!.$1.toLowerCase()));
  final supplementRows = <SupplementRow>[
    for (final id in ids)
      () {
        final (name, type, target) = rowsById[id]!;
        final c = counts[id] ?? List.filled(kWeekDays, 0);
        return SupplementRow(name, type, target, c, [
          for (var i = 0; i < kWeekDays; i++)
            supplementCell(
              type: type,
              dailyTargetCount: target,
              count: c[i],
              counted: scores[i].counted,
              isToday: isToday(cols[i]),
              isFuture: isFuture(cols[i]),
            ),
        ]);
      }(),
  ];

  return WeekData(
    weekStart: start,
    days: cols,
    scorecard: scorecard,
    charts: charts,
    weight: weight,
    supplements: supplementRows,
    fasting: [for (final d in cols) fastDays.contains(d)],
    isCurrentWeek: start == weekStartOf(t0),
  );
}
