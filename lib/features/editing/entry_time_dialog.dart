import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/features/editing/edit_format.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

/// Slice 5 shared time picker (FSD §10 — decided 2026-12-21: the Slice 4
/// fast picker, generalized). Day chips for the editable window (Today,
/// Yesterday, then "Fri 12/18") + the system time picker. Whole minutes.
/// [validate] runs live and returns error text or null; an error shows
/// inline and disables the confirm button.
Future<DateTime?> pickEntryTime(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required String? Function(DateTime t, DateTime now) validate,
  DateTime? initial,
}) {
  DateTime minute(DateTime t) =>
      DateTime(t.year, t.month, t.day, t.hour, t.minute);
  var picked = minute(initial ?? DateTime.now());

  return showDialog<DateTime>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final now = DateTime.now();
        final days = windowDays(now);
        final error = validate(picked, now);

        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final d in days)
                    ChoiceChip(
                      label: Text(dayChipLabel(d, now)),
                      selected: dayOf(picked) == d,
                      onSelected: (_) => setState(
                        () => picked = DateTime(
                          d.year,
                          d.month,
                          d.day,
                          picked.hour,
                          picked.minute,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    fmtDayClock(picked),
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(picked),
                      );
                      if (t == null) return;
                      setState(
                        () => picked = DateTime(
                          picked.year,
                          picked.month,
                          picked.day,
                          t.hour,
                          t.minute,
                        ),
                      );
                    },
                    child: const Text('Change time'),
                  ),
                ],
              ),
              if (error != null)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: error == null
                  ? () => Navigator.pop(ctx, picked)
                  : null,
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    ),
  );
}
