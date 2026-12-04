import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/features/attention/verify_review_screen.dart';
import 'package:calorie_tracking_app/features/entry/meal_time.dart';
import 'package:calorie_tracking_app/features/history/history_data.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';

/// Device-format clock time ("7:05 AM" / "07:05").
String _time(BuildContext context, DateTime t) => MaterialLocalizations.of(
        context)
    .formatTimeOfDay(TimeOfDay.fromDateTime(t.toLocal()),
        alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat);

/// Slice 4 FSD §3.5 H3–H4 — one day's entries under its header: food by
/// meal type (breakfast, lunch, snack, dinner), then Water, Supplements,
/// Weight. Read-only.
/// H5 markers: cloud-off = not yet backed up (id in the outbox);
/// "unverified — not counted" on food; tapping unverified opens its review.
class DayEntries extends StatelessWidget {
  final HistoryDay day;

  /// Entity ids with an outbox row still waiting to drain.
  final Set<String> pending;
  const DayEntries({super.key, required this.day, required this.pending});

  @override
  Widget build(BuildContext context) {
    if (day.isEmpty) return const SizedBox.shrink();
    final meals = day.foodByMeal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final m in meals.entries) ...[
            _Section(mealTypeLabel(m.key)),
            for (final e in m.value) _FoodRow(
                  key: ValueKey(e.id),
                  entry: e,
                  pending: pending.contains(e.id)),
          ],
          if (day.water.isNotEmpty) ...[
            _Section('Water · ${fmtNum(day.waterTotal)} oz'),
            for (final w in day.water)
              _LineRow('${fmtNum(w.amount)} oz', _time(context, w.entryTimestamp),
                  pending: pending.contains(w.id)),
          ],
          if (day.supplements.isNotEmpty) ...[
            _Section('Supplements · ${day.supplements.length} taken'),
            for (final s in day.supplements)
              _LineRow(s.name, _time(context, s.entry.entryTimestamp),
                  pending: pending.contains(s.entry.id)),
          ],
          if (day.weight != null) ...[
            const _Section('Weight'),
            _LineRow('${fmtLbs(day.weight!.weight)} lbs',
                _time(context, day.weight!.entryTimestamp),
                pending: pending.contains(day.weight!.id)),
          ],
          // F4: start / end times on the start and end days (2026-12-03).
          if (day.fastStarts.isNotEmpty || day.fastEnds.isNotEmpty) ...[
            const _Section('Fasting'),
            for (final f in day.fastEnds)
              _LineRow('Fast ended', _time(context, f.end!),
                  pending: pending.contains(f.id)),
            for (final f in day.fastStarts)
              _LineRow('Fast started', _time(context, f.start),
                  pending: pending.contains(f.id)),
          ],
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String text;
  const _Section(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
        child: Text(text,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary)),
      );
}

/// Water / supplement / weight: one line per entry.
class _LineRow extends StatelessWidget {
  final String text;
  final String time;
  final bool pending;
  const _LineRow(this.text, this.time, {this.pending = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
        child: Row(
          children: [
            Expanded(child: Text(text)),
            Text(time, style: Theme.of(context).textTheme.bodySmall),
            _CloudSlot(pending),
          ],
        ),
      );
}

/// H4: compact food row (name · portion · kcal · time); tap → all 8 values.
class _FoodRow extends StatefulWidget {
  final FoodEntry entry;
  final bool pending;
  const _FoodRow(
      {super.key, required this.entry, required this.pending});

  @override
  State<_FoodRow> createState() => _FoodRowState();
}

class _FoodRowState extends State<_FoodRow> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final small = Theme.of(context).textTheme.bodySmall;
    final unverified = !e.isVerified;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      // Unverified → its review (Slice 2 verify()); otherwise expand.
      onTap: unverified
          ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => VerifyReviewScreen(entry: e),
              ))
          : () => setState(() => _open = !_open),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${e.name} · ${fmtNum(e.quantity)} ${e.unit.name}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text('${e.calories.round()} kcal',
                    style: unverified ? TextStyle(color: muted) : null),
                const SizedBox(width: 12),
                Text(_time(context, e.entryTimestamp), style: small),
                _CloudSlot(widget.pending),
              ],
            ),
            if (unverified)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text('Unverified — not counted · tap to review',
                    style: small?.copyWith(
                        color: Theme.of(context).colorScheme.tertiary)),
              ),
            if (_open && !unverified)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 2,
                  children: [
                    for (final (label, v, unit) in [
                      ('Calories', e.calories, 'kcal'),
                      ('Protein', e.proteinG, 'g'),
                      ('Carbs', e.carbsG, 'g'),
                      ('Fats', e.fatsG, 'g'),
                      ('Fiber', e.fiberG, 'g'),
                      ('Added sugar', e.addedSugarG, 'g'),
                      ('Fruit', e.fruitCups, 'cups'),
                      ('Veggies', e.veggieCups, 'cups'),
                    ])
                      Text('$label ${fmtNum(v)} $unit', style: small),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Fixed-width trailing slot so rows line up; cloud-off icon when the entry
/// isn't backed up yet (H5).
class _CloudSlot extends StatelessWidget {
  final bool pending;
  const _CloudSlot(this.pending);

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 28,
        child: pending
            ? Tooltip(
                message: 'Not yet backed up',
                child: Icon(Icons.cloud_off,
                    size: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              )
            : null,
      );
}
