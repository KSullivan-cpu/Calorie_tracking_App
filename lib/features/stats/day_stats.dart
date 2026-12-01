/// Slice 4 computation layer (FSD §4.1–§4.3, §4.5). Pure functions over
/// per-day inputs so Today, History and Trends share one set of rules and
/// the rules can be unit-tested without the database.
library;

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart';

/// Local calendar day (time dropped).
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// [d] shifted by [n] calendar days (DST-safe; never Duration-based).
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// One local day's raw inputs.
class DayInput {
  /// Active food entries that day (verified or not). ≥ 1 → the day counts.
  final int foodCount;

  /// Summed totals; unverified entries already count as zero.
  final DayTotals totals;

  /// Water that day (oz). A counted day with none = 0.
  final double waterOz;

  const DayInput({
    this.foodCount = 0,
    this.totals = const DayTotals(),
    this.waterOz = 0,
  });

  /// T6: a day counts only with ≥ 1 food entry.
  bool get counted => foodCount > 0;
}

/// Group entries into local days. Days with only water still appear (not
/// counted) so History can show them.
Map<DateTime, DayInput> groupByDay(
    List<FoodEntry> food, List<WaterEntry> water) {
  final foodByDay = <DateTime, List<FoodEntry>>{};
  for (final e in food) {
    foodByDay.putIfAbsent(dayOf(e.entryTimestamp), () => []).add(e);
  }
  final waterByDay = <DateTime, double>{};
  for (final w in water) {
    final d = dayOf(w.entryTimestamp);
    waterByDay[d] = (waterByDay[d] ?? 0) + w.amount;
  }
  return {
    for (final d in {...foodByDay.keys, ...waterByDay.keys})
      d: DayInput(
        foodCount: foodByDay[d]?.length ?? 0,
        totals: sumEntries(foodByDay[d] ?? const []),
        waterOz: waterByDay[d] ?? 0,
      ),
  };
}

/// Scored metrics for a day (§4.1): the 8 food metrics + water, each only
/// when its target is set. Supplements / weight are not scored.
List<MetricRow> scoredRows(DayInput d, PerUserTarget? t) => [
      ...buildMetricRowsFromTotals(d.totals, t),
      if (t?.waterTarget != null)
        MetricRow(
          label: 'Water',
          consumed: d.waterOz,
          target: t!.waterTarget,
          unit: 'oz',
          kind: MetricKind.buildUp,
        ),
    ];

/// §4.1 "met": build-up ≥ target; stay-under ≤ limit.
bool isMet(MetricRow r) => r.kind == MetricKind.buildUp
    ? r.consumed >= r.target!
    : r.consumed <= r.target!;

/// One day's score (scorecard cell row, "X of Y met", best / worst day).
class DayScore {
  final DateTime day;

  /// ≥ 1 food entry (T6). Not counted → "no data".
  final bool counted;

  /// Today: shown "so far", never scored met / missed.
  final bool inProgress;

  /// Scored rows (empty when not counted).
  final List<MetricRow> rows;

  const DayScore(this.day, this.counted, this.inProgress, this.rows);

  int get scored => rows.length;
  int get met => rows.where(isMet).length;

  /// Contributes to scorecards / composite / best-worst.
  bool get scorable => counted && !inProgress && scored > 0;
}

DayScore scoreDay(
    DateTime day, DayInput? d, PerUserTarget? t, DateTime today) {
  final input = d ?? const DayInput();
  return DayScore(
    day,
    input.counted,
    dayOf(day) == dayOf(today),
    input.counted ? scoredRows(input, t) : const [],
  );
}

// ---------------------------------------------------------------------------
// Rolling averages (§4.3)
// ---------------------------------------------------------------------------

const int kAvgWindowDays = 7;
const int kMinAvgDays = 2;

/// Values that feed the calorie average: counted days only, excluding full
/// fasting days (§4.5 LG-1) and today (in progress).
/// [fullFastDays] is empty until the Fast period lands (Stage 6).
Map<DateTime, double> calorieAvgValues(
  Map<DateTime, DayInput> days,
  DateTime today, {
  Set<DateTime> fullFastDays = const {},
}) =>
    {
      for (final e in days.entries)
        if (e.value.counted &&
            dayOf(e.key) != dayOf(today) &&
            !fullFastDays.contains(dayOf(e.key)))
          dayOf(e.key): e.value.totals.calories,
    };

/// Values that feed the water average: counted days only (a counted day with
/// no water = 0), today excluded. Fasting doesn't change water (§4.5).
Map<DateTime, double> waterAvgValues(
        Map<DateTime, DayInput> days, DateTime today) =>
    {
      for (final e in days.entries)
        if (e.value.counted && dayOf(e.key) != dayOf(today))
          dayOf(e.key): e.value.waterOz,
    };

/// Average of [values] over the 7 days ending on [lastDay] (inclusive).
/// Fewer than 2 included days → null ("—").
/// Today tile: lastDay = yesterday. Chart line at completed day D: lastDay = D.
double? rollingAvg(Map<DateTime, double> values, DateTime lastDay) {
  final last = dayOf(lastDay);
  final first = addDays(last, -(kAvgWindowDays - 1));
  final inWindow = [
    for (final e in values.entries)
      if (!e.key.isBefore(first) && !e.key.isAfter(last)) e.value,
  ];
  if (inWindow.length < kMinAvgDays) return null;
  return inWindow.reduce((a, b) => a + b) / inWindow.length;
}

// ---------------------------------------------------------------------------
// Period summary — Week / Month (§4.1, §4.2, §4.5)
// ---------------------------------------------------------------------------

/// One scored metric over a period.
class MetricSummary {
  final String label;
  final MetricKind kind;
  final String unit;

  /// Average daily value over counted days. Calories also include zero-food
  /// full fasting days at 0 kcal (§4.5). Null when no days.
  final double? average;

  /// Counted days the metric was met.
  final int daysHit;

  /// Counted days scored.
  final int daysScored;

  /// Build-up: avg of min(value ÷ target, 1). Stay-under: avg value ÷ limit.
  final double? attainment;

  const MetricSummary({
    required this.label,
    required this.kind,
    required this.unit,
    required this.average,
    required this.daysHit,
    required this.daysScored,
    required this.attainment,
  });
}

class PeriodSummary {
  /// Days in the period, oldest first (incl. uncounted / in progress).
  final List<DayScore> days;

  /// Metric-days met ÷ scored metric-days over completed counted days.
  /// Null when nothing scored.
  final double? composite;

  /// Most / fewest metrics met (ties → most recent). Null when none.
  final DateTime? bestDay;
  final DateTime? worstDay;

  final List<MetricSummary> metrics;

  const PeriodSummary(
      this.days, this.composite, this.bestDay, this.worstDay, this.metrics);
}

/// Summarise [from, toExclusive). Today (if inside) is in progress and is
/// excluded from every total. Scoring uses current targets (no target
/// history, §4.1).
PeriodSummary summarizePeriod({
  required Map<DateTime, DayInput> days,
  required PerUserTarget? targets,
  required DateTime from,
  required DateTime toExclusive,
  required DateTime today,
  Set<DateTime> fullFastDays = const {},
}) {
  final scores = <DayScore>[];
  for (var d = dayOf(from);
      d.isBefore(dayOf(toExclusive));
      d = addDays(d, 1)) {
    scores.add(scoreDay(d, days[d], targets, today));
  }
  final done = scores.where((s) => s.scorable).toList();

  final metDays = done.fold<int>(0, (a, s) => a + s.met);
  final scoredDays = done.fold<int>(0, (a, s) => a + s.scored);
  final composite = scoredDays == 0 ? null : metDays / scoredDays;

  DayScore? best, worst;
  for (final s in done) {
    // Oldest → newest, so ">=" / "<=" lets the most recent tie win.
    if (best == null || s.met >= best.met) best = s;
    if (worst == null || s.met <= worst.met) worst = s;
  }

  // Per-metric rows, keyed by label in scoredRows order.
  final labels = <String>[];
  final byLabel = <String, List<MetricRow>>{};
  for (final s in done) {
    for (final r in s.rows) {
      if (!byLabel.containsKey(r.label)) labels.add(r.label);
      byLabel.putIfAbsent(r.label, () => []).add(r);
    }
  }
  // Zero-food full fasting days in the period, completed (calories at 0).
  final zeroFastDays = scores
      .where((s) =>
          !s.counted &&
          !s.inProgress &&
          fullFastDays.contains(s.day))
      .length;

  final metrics = <MetricSummary>[
    for (final label in labels)
      () {
        final rows = byLabel[label]!;
        final first = rows.first;
        final isCalories = label == 'Calories';
        final n = rows.length + (isCalories ? zeroFastDays : 0);
        final sum = rows.fold<double>(0, (a, r) => a + r.consumed);
        final att = rows.fold<double>(0, (a, r) {
          final ratio = r.target! == 0 ? 0.0 : r.consumed / r.target!;
          return a +
              (first.kind == MetricKind.buildUp
                  ? (ratio > 1 ? 1.0 : ratio)
                  : ratio);
        });
        return MetricSummary(
          label: label,
          kind: first.kind,
          unit: first.unit,
          average: n == 0 ? null : sum / n,
          daysHit: rows.where(isMet).length,
          daysScored: rows.length,
          attainment: rows.isEmpty ? null : att / rows.length,
        );
      }(),
  ];

  return PeriodSummary(scores, composite, best?.day, worst?.day, metrics);
}
