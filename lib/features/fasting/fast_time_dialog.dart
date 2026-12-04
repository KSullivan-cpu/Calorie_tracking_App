import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

/// Start / End time picker (Slice 4 FSD §3.2): defaults to now, editable up
/// to 48 h back. Day chips (Today / Yesterday / 2 days ago) + the system
/// time picker. Whole minutes only (see FastPeriodDao._sec). [validate]
/// runs live; an error shows inline and disables the confirm button, so the
/// picker stays open until the time is valid.
Future<DateTime?> pickFastTime(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required FastRuleError? Function(DateTime t, DateTime now) validate,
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
        final today = dayOf(now);
        final days = [today, addDays(today, -1), addDays(today, -2)];
        String dayLabel(int i) =>
            const ['Today', 'Yesterday', '2 days ago'][i];
        final error = validate(picked, now);

        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                children: [
                  for (var i = 0; i < days.length; i++)
                    ChoiceChip(
                      label: Text(dayLabel(i)),
                      selected: dayOf(picked) == days[i],
                      onSelected: (_) => setState(() => picked = DateTime(
                          days[i].year,
                          days[i].month,
                          days[i].day,
                          picked.hour,
                          picked.minute)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(fmtDayClock(picked),
                      style: Theme.of(ctx).textTheme.titleMedium),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(picked),
                      );
                      if (t == null) return;
                      setState(() => picked = DateTime(picked.year,
                          picked.month, picked.day, t.hour, t.minute));
                    },
                    child: const Text('Change time'),
                  ),
                ],
              ),
              if (error != null)
                Text(fastErrorText(error),
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: error == null ? () => Navigator.pop(ctx, picked) : null,
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    ),
  );
}
