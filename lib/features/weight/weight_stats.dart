/// Weight calculations (Slice 4 FSD §3.3, §4.3, §4.4). Pure functions over
/// a reading list so they can be unit-tested without the database.
library;

/// One reading: local time + lbs.
class WeightPoint {
  final DateTime at;
  final double lbs;
  const WeightPoint(this.at, this.lbs);
}

/// Minimum readings in the window before an average shows (R1).
const int kMinWeightReadings = 2;

/// Rolling-average window in days, inclusive of the end day (R1).
const int kWeightAvgDays = 7;

/// Local calendar day (time dropped).
DateTime localDay(DateTime t) => DateTime(t.year, t.month, t.day);

/// Whole calendar days from [a]'s day to [b]'s day (DST-safe).
int calendarDaysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day)
        .difference(DateTime.utc(a.year, a.month, a.day))
        .inDays;

/// 7-day weight average for the window ending on [endDay] (inclusive):
/// every reading whose local day falls in [endDay − 6, endDay]. Fewer than
/// [kMinWeightReadings] → null ("—"). The Today tile passes today (§4.3:
/// weight includes today); chart lines pass each day D.
double? weightAvgEndingOn(List<WeightPoint> readings, DateTime endDay) {
  final inWindow = readings.where((r) {
    final d = calendarDaysBetween(r.at, endDay);
    return d >= 0 && d < kWeightAvgDays;
  }).toList();
  if (inWindow.length < kMinWeightReadings) return null;
  return inWindow.map((r) => r.lbs).reduce((a, b) => a + b) / inWindow.length;
}

/// The tile's change line (§3.3, W7).
class WeightChange {
  /// latest − comparison reading (negative = lost).
  final double delta;

  /// Calendar days between the comparison reading and the latest.
  final int days;

  /// true = fewer than 30 days of history → compared with the first reading.
  final bool sinceFirst;

  const WeightChange(this.delta, this.days, this.sinceFirst);
}

/// 30-day change. [readings] oldest first (one per day).
/// - One reading or none → null (no change line).
/// - First reading less than 30 days before the latest → latest − first,
///   "since first reading".
/// - Otherwise latest − the reading closest to 30 days before the latest
///   (tie → the earlier reading); the label shows the actual span.
WeightChange? thirtyDayChange(List<WeightPoint> readings) {
  if (readings.length < 2) return null;
  final latest = readings.last;
  final first = readings.first;
  final history = calendarDaysBetween(first.at, latest.at);
  if (history < 30) {
    return WeightChange(latest.lbs - first.lbs, history, true);
  }
  WeightPoint? best;
  int? bestGap;
  for (final r in readings.take(readings.length - 1)) {
    final gap = (calendarDaysBetween(r.at, latest.at) - 30).abs();
    if (bestGap == null || gap < bestGap) {
      best = r;
      bestGap = gap;
    }
  }
  return WeightChange(latest.lbs - best!.lbs,
      calendarDaysBetween(best.at, latest.at), false);
}

/// Chart header "Start · Now · change" (§3.3). Start = first reading.
class WeightSpan {
  final double start, now, change;
  const WeightSpan(this.start, this.now, this.change);
}

WeightSpan? startNowChange(List<WeightPoint> readings) {
  if (readings.isEmpty) return null;
  final s = readings.first.lbs, n = readings.last.lbs;
  return WeightSpan(s, n, n - s);
}
