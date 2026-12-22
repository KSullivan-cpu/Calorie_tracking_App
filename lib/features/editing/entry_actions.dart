import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/weight_entry_dao.dart';
import 'package:calorie_tracking_app/features/editing/edit_format.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:calorie_tracking_app/features/editing/entry_time_dialog.dart';
import 'package:calorie_tracking_app/features/entry/entry_screen.dart';
import 'package:calorie_tracking_app/features/entry/food_edit.dart';
import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';
import 'package:calorie_tracking_app/features/quicklog/quick_log_screen.dart'
    show kLargeWaterOz, kUndoDuration;
import 'package:calorie_tracking_app/features/weight/weight_format.dart';

/// Slice 5 Stage 2 — History edit / delete actions (FSD §3.5–§3.7).
/// Each action calls its DAO, then shows the confirmation with Undo (Slice 3
/// D4 pattern; Undo = the shared restore). A refusal shows a plain message
/// and changes nothing. Food edit opens the log screen in edit mode (Stage 4).

String _num(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

void _confirm(
  BuildContext context,
  String message,
  Future<void> Function() undo,
) => _confirmOn(ScaffoldMessenger.of(context), message, undo);

/// As [_confirm], for a messenger taken before the row could disappear.
void _confirmOn(
  ScaffoldMessengerState m,
  String message,
  Future<void> Function() undo,
) {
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

/// Food: the full review card (FSD §3.4). The screen saves or deletes and
/// hands back the Undo. The messenger is taken first: a move to another day
/// or a delete removes this History row while the screen is open.
Future<void> editFood(BuildContext context, FoodEntry e) async {
  final m = ScaffoldMessenger.of(context);
  final r = await Navigator.of(context).push<FoodEditResult>(
    MaterialPageRoute(builder: (_) => EntryScreen(userId: e.userId, entry: e)),
  );
  if (r == null) return;
  _confirmOn(
    m,
    '${r.deleted ? 'Deleted' : 'Updated'} ${r.name}',
    () => db.foodEntryDao.restore(r.undo),
  );
}

/// Water: amount only (E5). > 100 oz asks first, as on add (Slice 3 D4).
Future<void> editWater(BuildContext context, WaterEntry w) async {
  final oz = (await showDialog<(double, DateTime?)>(
    context: context,
    builder: (_) => _AmountDialog(
        title: 'Edit water', suffix: 'oz', initial: _num(w.amount)),
  ))
      ?.$1;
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
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  await _run(context, () => db.waterEntryDao.editAmount(w.id, oz),
      'Water changed to ${_num(oz)} oz', db.waterEntryDao.restore);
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
  final r = await showDialog<(double, DateTime?)>(
    context: context,
    builder: (_) => _AmountDialog(
        title: 'Edit weight',
        suffix: 'lbs',
        initial: fmtLbs(w.weight),
        time: w.entryTimestamp),
  );
  if (r == null || !context.mounted) return;
  final lbs = r.$1;
  final time = r.$2 ?? w.entryTimestamp;
  final timeChanged = time != w.entryTimestamp;
  if (lbs == w.weight && !timeChanged) return;
  await _run(
      context,
      () => db.weightEntryDao.editEntry(w.id,
          lbs: lbs == w.weight ? null : lbs,
          newTime: timeChanged ? time : null),
      'Weight updated',
      db.weightEntryDao.restore);
}

/// Amount entry dialog for water / weight. Owns its TextEditingController
/// so it is disposed with the dialog, after the close animation (a
/// controller disposed by the caller while the dialog was still animating
/// out crashed on the phone, 2026-12-21). With [time], also shows the time
/// and a Change time button (weight). Pops (amount, time) on Save.
class _AmountDialog extends StatefulWidget {
  final String title;
  final String suffix;
  final String initial;
  final DateTime? time;
  const _AmountDialog(
      {required this.title,
      required this.suffix,
      required this.initial,
      this.time});

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initial);
  late DateTime? _time = widget.time;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = double.tryParse(_ctrl.text.trim());
    final valid = v != null && v > 0;
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(suffixText: widget.suffix),
            onChanged: (_) => setState(() {}),
          ),
          if (_time != null) ...[
            const SizedBox(height: 12),
            Row(children: [
              Text(fmtDayClock(_time!)),
              const Spacer(),
              TextButton(
                onPressed: () async {
                  final t = await pickEntryTime(
                    context,
                    title: 'Weighed at',
                    confirmLabel: 'OK',
                    initial: _time,
                    validate: (t, now) {
                      final e = checkNewTime(t, now);
                      return e == null ? null : editWindowErrorText(e);
                    },
                  );
                  if (t != null && mounted) setState(() => _time = t);
                },
                child: const Text('Change time'),
              ),
            ]),
          ],
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(context, (v!, _time))
              : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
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
