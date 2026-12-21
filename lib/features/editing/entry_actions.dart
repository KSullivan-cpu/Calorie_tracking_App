import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/weight_entry_dao.dart';
import 'package:calorie_tracking_app/features/editing/edit_format.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:calorie_tracking_app/features/editing/entry_time_dialog.dart';
import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';
import 'package:calorie_tracking_app/features/quicklog/quick_log_screen.dart'
    show kLargeWaterOz, kUndoDuration;
import 'package:calorie_tracking_app/features/weight/weight_format.dart';

/// Slice 5 Stage 2 — History edit / delete actions (FSD §3.5–§3.7).
/// Each action calls its DAO, then shows the confirmation with Undo (Slice 3
/// D4 pattern; Undo = the shared restore). A refusal shows a plain message
/// and changes nothing. Food edit arrives in Stage 4 (review card).

String _num(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

void _confirm(
  BuildContext context,
  String message,
  Future<void> Function() undo,
) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: kUndoDuration,
      persist: false,
      action: SnackBarAction(label: 'Undo', onPressed: undo),
    ),
  );
}

void _notify(BuildContext context, String message) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(content: Text(message)));
}

/// Runs [action]; maps the known refusals to a message. True on success.
Future<bool> _guard(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
    return true;
  } on EditWindowException catch (e) {
    if (context.mounted) {
      _notify(
        context,
        e.error == EditWindowError.outsideWindow
            ? 'That entry is older than 7 days and can no longer be changed'
            : editWindowErrorText(e.error),
      );
    }
  } on FastRuleException catch (e) {
    if (context.mounted) _notify(context, fastErrorText(e.error));
  } on WeightDayTakenException {
    if (context.mounted) {
      _notify(context, 'That day already has a weight reading');
    }
  }
  return false;
}

/// Runs [action] under [_guard]; on success shows [message] with an Undo
/// that passes the returned snapshot to [undo].
Future<void> _run<U>(
  BuildContext context,
  Future<U> Function() action,
  String message,
  Future<void> Function(U) undo,
) async {
  late final U u;
  final ok = await _guard(context, () async {
    u = await action();
  });
  if (ok && context.mounted) _confirm(context, message, () => undo(u));
}

/// Is this entry time inside the editable window right now?
bool canEdit(DateTime entryTs) =>
    checkEditable(entryTs, DateTime.now()) == null;

/// Fast rows: editable while running or when the end is inside the window.
bool canEditFast(FastSpan f) => fastEditable(f.end, DateTime.now());

// ------------------------------------------------------------------ delete

Future<void> deleteFood(BuildContext context, FoodEntry e) async {
  await _run(
    context,
    () => db.foodEntryDao.softDelete(e.id),
    'Deleted ${e.name}',
    db.foodEntryDao.restore,
  );
}

Future<void> deleteWater(BuildContext context, WaterEntry w) async {
  final what = '${_num(w.amount)} oz of water';
  await _run(
    context,
    () => db.waterEntryDao.softDelete(w.id),
    'Deleted $what',
    db.waterEntryDao.restore,
  );
}

Future<void> deleteSupplement(
  BuildContext context,
  SupplementEntry s,
  String name,
) async {
  await _run(
    context,
    () => db.supplementEntryDao.softDelete(s.id),
    'Deleted $name',
    db.supplementEntryDao.restore,
  );
}

Future<void> deleteWeight(BuildContext context, WeightEntry w) async {
  final what = '${fmtLbs(w.weight)} lbs';
  await _run(
    context,
    () => db.weightEntryDao.softDelete(w.id),
    'Deleted $what',
    db.weightEntryDao.restore,
  );
}

/// Deletes the whole fast (from either its started or ended row).
Future<void> deleteFast(BuildContext context, FastSpan f) async {
  if (f.id == null) return;
  await _run(
    context,
    () => db.fastPeriodDao.softDelete(f.id!),
    'Deleted fast',
    db.fastPeriodDao.restore,
  );
}

// -------------------------------------------------------------------- edit

/// Water: amount only (E5). > 100 oz asks first, as on add (Slice 3 D4).
Future<void> editWater(BuildContext context, WaterEntry w) async {
  final ctrl = TextEditingController(text: _num(w.amount));
  final oz = await showDialog<double>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final v = double.tryParse(ctrl.text.trim());
        final valid = v != null && v > 0;
        return AlertDialog(
          title: const Text('Edit water'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(suffixText: 'oz'),
            onChanged: (_) => setState(() {}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: valid ? () => Navigator.pop(ctx, v) : null,
              child: const Text('Save'),
            ),
          ],
        );
      },
    ),
  );
  ctrl.dispose();
  if (oz == null || oz == w.amount || !context.mounted) return;
  if (oz > kLargeWaterOz) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Large amount'),
        content: Text('Save ${_num(oz)} oz of water?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  await _run(
    context,
    () => db.waterEntryDao.editAmount(w.id, oz),
    'Water changed to ${_num(oz)} oz',
    db.waterEntryDao.restore,
  );
}

/// Supplement: time only (wrong supplement = delete + re-add).
Future<void> editSupplementTime(
  BuildContext context,
  SupplementEntry s,
  String name,
) async {
  final t = await pickEntryTime(
    context,
    title: '$name taken at',
    confirmLabel: 'Save',
    initial: s.entryTimestamp,
    validate: (t, now) {
      final e = checkNewTime(t, now);
      return e == null ? null : editWindowErrorText(e);
    },
  );
  if (t == null || !context.mounted) return;
  await _run(
    context,
    () => db.supplementEntryDao.editTime(s.id, t),
    '$name moved to ${fmtDayClock(t)}',
    db.supplementEntryDao.restore,
  );
}

/// Weight: value and / or time. A move onto a day with a reading is blocked
/// by the DAO (CG-1) and shown as a message.
Future<void> editWeight(BuildContext context, WeightEntry w) async {
  final ctrl = TextEditingController(text: fmtLbs(w.weight));
  var time = w.entryTimestamp;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final v = double.tryParse(ctrl.text.trim());
        final valid = v != null && v > 0;
        return AlertDialog(
          title: const Text('Edit weight'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(suffixText: 'lbs'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(fmtDayClock(time)),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      final t = await pickEntryTime(
                        ctx,
                        title: 'Weighed at',
                        confirmLabel: 'OK',
                        initial: time,
                        validate: (t, now) {
                          final e = checkNewTime(t, now);
                          return e == null ? null : editWindowErrorText(e);
                        },
                      );
                      if (t != null) setState(() => time = t);
                    },
                    child: const Text('Change time'),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: valid ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Save'),
            ),
          ],
        );
      },
    ),
  );
  final lbs = double.tryParse(ctrl.text.trim());
  ctrl.dispose();
  if (saved != true || lbs == null || !context.mounted) return;
  final timeChanged = time != w.entryTimestamp;
  if (lbs == w.weight && !timeChanged) return;
  await _run(
    context,
    () => db.weightEntryDao.editEntry(
      w.id,
      lbs: lbs == w.weight ? null : lbs,
      newTime: timeChanged ? time : null,
    ),
    'Weight updated',
    db.weightEntryDao.restore,
  );
}

/// Fast start (IC-2 rule, live in the picker; overlap checked on save).
Future<void> editFastStart(BuildContext context, FastSpan f) async {
  if (f.id == null) return;
  final t = await pickEntryTime(
    context,
    title: 'Fast started at',
    confirmLabel: 'Save',
    initial: f.start,
    validate: (t, now) {
      final e = checkStartEdit(f.start, t, f.end ?? now, now);
      return e == null ? null : fastErrorText(e);
    },
  );
  if (t == null || t == f.start || !context.mounted) return;
  await _run(
    context,
    () => db.fastPeriodDao.editFast(f.id!, start: t),
    'Fast start moved to ${fmtDayClock(t)}',
    db.fastPeriodDao.restore,
  );
}

/// Fast end (ended fasts only — a running fast is ended from Quick log).
Future<void> editFastEnd(BuildContext context, FastSpan f) async {
  if (f.id == null || f.end == null) return;
  final t = await pickEntryTime(
    context,
    title: 'Fast ended at',
    confirmLabel: 'Save',
    initial: f.end,
    validate: (t, now) {
      final e = checkEnd(t, f.start, now);
      return e == null ? null : fastErrorText(e);
    },
  );
  if (t == null || t == f.end || !context.mounted) return;
  await _run(
    context,
    () => db.fastPeriodDao.editFast(f.id!, end: t),
    'Fast end moved to ${fmtDayClock(t)}',
    db.fastPeriodDao.restore,
  );
}
