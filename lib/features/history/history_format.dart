/// Slice 4 Stage 4 — History header text (FSD §3.5 H2, §4.1 T6).
/// Pure so the copy rules are unit-testable.
library;

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/features/dashboard/day_totals.dart'
    show macroShares;
import 'package:calorie_tracking_app/features/history/history_data.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';

/// Whole numbers plain, otherwise one decimal ("48", "12.5").
String fmtNum(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

/// "Today" / "Yesterday" / "Mon, Nov 23".
String historyDayLabel(DateTime day, DateTime today) {
  final d = dayOf(day), t = dayOf(today);
  if (d == t) return 'Today';
  if (d == addDays(t, -1)) return 'Yesterday';
  return fmtReadingDate(d);
}

/// H2 compact line, segments joined by " · ":
/// calories vs target · "X of Y met" (today: "so far") · water · weight.
/// Not counted (no food) → "No data" replaces calories + met (T6); water and
/// weight still show when logged. Untargeted segment → value only. No scored
/// metrics tracked → met segment omitted. "Fasting" last on any day a fast
/// overlaps (F4).
String compactHeader(HistoryDay h, PerUserTarget? t, DateTime today) {
  final parts = <String>[];
  final score = scoreDay(h.day, h.input, t, today);
  if (!h.input.counted) {
    parts.add('No data');
  } else {
    final cal = h.input.totals.calories.round();
    final calTarget = t?.calorieTarget;
    parts.add(calTarget == null ? '$cal kcal' : '$cal / $calTarget kcal');
    if (score.scored > 0) {
      parts.add(
        '${score.met} of ${score.scored} met'
        '${score.inProgress ? ' so far' : ''}',
      );
    }
  }
  final waterTarget = t?.waterTarget;
  if (h.water.isNotEmpty || (h.input.counted && waterTarget != null)) {
    final w = fmtNum(h.waterTotal);
    parts.add(
      waterTarget == null
          ? '$w oz water'
          : '$w / ${fmtNum(waterTarget)} oz water',
    );
  }
  if (h.weight != null) parts.add('${fmtLbs(h.weight!.weight)} lbs');
  if (h.fasting) parts.add('Fasting');
  return parts.join(' · ');
}

/// One line of an expanded day header (H2).
class TotalLine {
  final String label;
  final String value;

  /// Completed counted day + scored metric → met / missed; otherwise null
  /// (untargeted, today in progress, or not a scored metric).
  final bool? met;
  const TotalLine(this.label, this.value, [this.met]);
}

/// H2 expanded totals: the 8 food metrics (Today's order — build-up, then
/// stay-under), then water, supplements, weight. Food lines only on a counted
/// day. Targeted metrics show "value / target"; carbs and fats are % of
/// macro calories (Addendum B), the same numbers as on Today. Met marks only
/// on completed days (§4.1).
List<TotalLine> expandedTotals(HistoryDay h, PerUserTarget? t, DateTime today) {
  final lines = <TotalLine>[];
  final score = scoreDay(h.day, h.input, t, today);
  final byLabel = {for (final r in score.rows) r.label: r};
  bool? metFor(String label) {
    final r = byLabel[label];
    return (r == null || score.inProgress) ? null : isMet(r);
  }

  String vt(double v, String unit, String label) {
    final r = byLabel[label];
    return r == null
        ? '${fmtNum(v)} $unit'
        : '${fmtNum(v)} / ${fmtNum(r.target!)} $unit';
  }

  if (h.input.counted) {
    final s = h.input.totals;
    final shares = macroShares(s);
    // [label, value, unit] in Today's order.
    final food = <(String, double, String)>[
      ('Fruit', s.fruitCups, 'cups'),
      ('Veggies', s.veggieCups, 'cups'),
      ('Protein', s.proteinG, 'g'),
      ('Fiber', s.fiberG, 'g'),
      ('Added sugar', s.addedSugarG, 'g'),
      ('Carbs', shares.carbs.roundToDouble(), '% of cals'),
      ('Fats', shares.fats.roundToDouble(), '% of cals'),
      ('Calories', s.calories.roundToDouble(), 'kcal'),
    ];
    for (final (label, v, unit) in food) {
      final r = byLabel[label];
      // Carbs / fats limits are % of calories too; round for display.
      final shown = r != null && unit == '% of cals'
          ? '${fmtNum(v)} / ${fmtNum(r.target!.roundToDouble())} $unit'
          : vt(v, unit, label);
      lines.add(TotalLine(label, shown, metFor(label)));
    }
  }
  if (h.water.isNotEmpty || byLabel.containsKey('Water')) {
    lines.add(
      TotalLine('Water', vt(h.waterTotal, 'oz', 'Water'), metFor('Water')),
    );
  }
  if (h.supplements.isNotEmpty) {
    final counts = <String, int>{};
    for (final s in h.supplements) {
      counts[s.name] = (counts[s.name] ?? 0) + 1;
    }
    final names = counts.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    lines.add(
      TotalLine(
        'Supplements',
        names.map((n) => counts[n] == 1 ? n : '$n ×${counts[n]}').join(', '),
      ),
    );
  }
  if (h.weight != null) {
    lines.add(TotalLine('Weight', '${fmtLbs(h.weight!.weight)} lbs'));
  }
  return lines;
}
