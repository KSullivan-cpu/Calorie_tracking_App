/// Slice 4 Stage 4 — History day buckets (FSD §3.5 H1–H3, §4.1).
/// Pure: the range reads go in, one [HistoryDay] per local day comes out,
/// newest first, so the bucketing can be unit-tested without the database.
library;

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

/// History loads this many days at a time (H1).
const int kHistoryPageDays = 7;

/// One local day in History: its stats input plus the entries to list.
class HistoryDay {
  final DateTime day;

  /// Feeds the header (counted / "No data", totals, "X of Y met").
  final DayInput input;

  /// Each list oldest first.
  final List<FoodEntry> food;
  final List<WaterEntry> water;
  final List<SupplementTaking> supplements;

  /// That day's reading, if any (one per day, W3).
  final WeightEntry? weight;

  /// F4: a fast overlaps this day ("Fasting" tag).
  final bool fasting;

  /// Fasts that start / end on this day (times listed under the entries).
  final List<FastSpan> fastStarts;
  final List<FastSpan> fastEnds;

  const HistoryDay({
    required this.day,
    required this.input,
    this.food = const [],
    this.water = const [],
    this.supplements = const [],
    this.weight,
    this.fasting = false,
    this.fastStarts = const [],
    this.fastEnds = const [],
  });

  /// Nothing logged at all — header only (decision 2026-12-01: empty days
  /// still show so gaps are visible).
  bool get isEmpty =>
      food.isEmpty &&
      water.isEmpty &&
      supplements.isEmpty &&
      weight == null &&
      fastStarts.isEmpty &&
      fastEnds.isEmpty;

  /// H3: food under meal-type headings in MealType order (breakfast, lunch,
  /// snack, dinner); empty meals omitted.
  Map<MealType, List<FoodEntry>> get foodByMeal => {
    for (final m in MealType.values)
      if (food.any((e) => e.mealType == m))
        m: food.where((e) => e.mealType == m).toList(),
  };

  double get waterTotal => water.fold(0.0, (a, w) => a + w.amount);
}

/// First day shown when [days] days are loaded, ending today (inclusive).
DateTime historyFrom(DateTime today, int days) =>
    addDays(dayOf(today), -(days - 1));

/// Bucket the range reads into every local day from [today] back to [from]
/// (inclusive), newest first. Entries outside the range are ignored.
List<HistoryDay> buildHistoryDays({
  required DateTime from,
  required DateTime today,
  List<FoodEntry> food = const [],
  List<WaterEntry> water = const [],
  List<SupplementTaking> supplements = const [],
  List<WeightEntry> weights = const [],
  List<FastSpan> fasts = const [],
  DateTime? now,
}) {
  final inputs = groupByDay(food, water);
  final fasting = fastDays(fasts, now ?? DateTime.now());
  Map<DateTime, List<T>> byDay<T>(List<T> xs, DateTime Function(T) at) {
    final m = <DateTime, List<T>>{};
    for (final x in xs) {
      m.putIfAbsent(dayOf(at(x)), () => []).add(x);
    }
    return m;
  }

  final foodBy = byDay(food, (e) => e.entryTimestamp);
  final waterBy = byDay(water, (e) => e.entryTimestamp);
  final suppBy = byDay(supplements, (e) => e.entry.entryTimestamp);
  final weightBy = byDay(weights, (e) => e.entryTimestamp);

  int byTime<T>(T a, T b, DateTime Function(T) at) => at(a).compareTo(at(b));

  final out = <HistoryDay>[];
  final first = dayOf(from);
  for (var d = dayOf(today); !d.isBefore(first); d = addDays(d, -1)) {
    final w = weightBy[d];
    out.add(
      HistoryDay(
        day: d,
        input: inputs[d] ?? const DayInput(),
        food: (foodBy[d] ?? [])
          ..sort((a, b) => byTime(a, b, (e) => e.entryTimestamp)),
        water: (waterBy[d] ?? [])
          ..sort((a, b) => byTime(a, b, (e) => e.entryTimestamp)),
        supplements: (suppBy[d] ?? [])
          ..sort((a, b) => byTime(a, b, (e) => e.entry.entryTimestamp)),
        // One active reading per day; if a stray second exists, show the latest.
        weight: w == null || w.isEmpty
            ? null
            : (w..sort((a, b) => byTime(a, b, (e) => e.entryTimestamp))).last,
        fasting: fasting.contains(d),
        fastStarts: [
          for (final f in fasts)
            if (dayOf(f.start) == d) f,
        ],
        fastEnds: [
          for (final f in fasts)
            if (f.end != null && dayOf(f.end!) == d) f,
        ],
      ),
    );
  }
  return out;
}

/// G7: History length (whole 7-day pages, at least [current]) that reaches
/// back to [day]. Days after today aren't reachable → [current].
int historyDaysToReach(DateTime today, DateTime day, int current) {
  final dayDiff = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  if (dayDiff < 0) return current;
  final needed = dayDiff + 1;
  final pages = (needed + kHistoryPageDays - 1) ~/ kHistoryPageDays;
  final days = pages * kHistoryPageDays;
  return days > current ? days : current;
}
