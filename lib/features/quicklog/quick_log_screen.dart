import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/daos/weight_entry_dao.dart';
import 'package:calorie_tracking_app/data/enums.dart';
import 'package:calorie_tracking_app/features/editing/edit_format.dart';
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:calorie_tracking_app/features/editing/entry_time_dialog.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/fasting/fasting_section.dart';
import 'package:calorie_tracking_app/features/settings/settings_screen.dart';
import 'package:calorie_tracking_app/features/supplements/supplement_status.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';

/// Named tunable constants (Slice 3 FSD §3.1, §10).
/// Any single water amount above this asks for confirmation first (D4).
const double kLargeWaterOz = 100;

/// A weight more than this far from the latest reading before today asks
/// for confirmation first (Slice 4 FSD §3.2, G6).
const double kWeightJumpLbs = 5;

/// How long the confirmation (and its Undo) stays visible.
const Duration kUndoDuration = Duration(seconds: 6);

/// Quick-log screen (Slice 3 FSD §3.1). Water (Stage 1) + supplements
/// (Stage 3) + empty states linking to Settings (Stage 4).
///
/// Degraded loop (MARD §2.4): Add auto-commits; the user stays on the screen
/// and the total updates in place (D3). The confirmation carries Undo (D4).
///
/// Slice 5 (§3.2–§3.3): [day] pre-sets the screen to a past day (History
/// "Add to this day"). Water is stamped at the current clock time on that
/// day; supplements and weight have a time option (default: now, or the
/// current clock time on [day]). Fasts use their own back-dated pickers.
class QuickLogScreen extends StatefulWidget {
  final String userId;

  /// Local-midnight day to log for; null = today.
  final DateTime? day;
  const QuickLogScreen({super.key, required this.userId, this.day});

  @override
  State<QuickLogScreen> createState() => _QuickLogScreenState();
}

class _QuickLogScreenState extends State<QuickLogScreen> {
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Ticked supplement ids (S3). Pruned to active rows on every list update
  /// (G5); cleared after Log.
  final Set<String> _ticked = {};
  bool _logging = false;

  // Weight (Slice 4 FSD §3.2, W1–W3).
  final _weight = TextEditingController();
  bool _weighing = false;
  String? _weightError;
  late final Stream<List<WeightEntry>> _weights =
      db.weightEntryDao.watchAll(widget.userId);

  /// Slice 5 time option: null = default ([_defaultTime]).
  DateTime? _suppTime;
  DateTime? _weightTime;

  /// The day this screen logs for (today unless pre-set).
  DateTime get _screenDay => widget.day ?? _todayStart;
  bool get _isPastDay => _screenDay != _todayStart;

  /// IC-3: now for today; the current clock time on a pre-set past day.
  DateTime _defaultTime() {
    final n = DateTime.now();
    if (!_isPastDay) return n;
    final d = _screenDay;
    return DateTime(d.year, d.month, d.day, n.hour, n.minute);
  }

  DateTime get _suppAt => _suppTime ?? _defaultTime();
  DateTime get _weightAt => _weightTime ?? _defaultTime();

  /// Explicit time to pass to the DAO, or null to let it use now.
  DateTime? _atFor(DateTime? chosen) =>
      chosen ?? (_isPastDay ? _defaultTime() : null);

  // Supplement stream cached per day so tick rebuilds don't resubscribe.
  // Follows the day of the chosen supplement time (§3.3).
  DateTime? _suppDay;
  Stream<List<SupplementCount>>? _suppStream;

  Stream<List<SupplementCount>> get _supplements {
    final at = _suppAt;
    final day = DateTime(at.year, at.month, at.day);
    if (_suppStream == null || _suppDay != day) {
      _suppDay = day;
      _suppStream =
          db.supplementEntryDao.watchDayCounts(widget.userId, day);
    }
    return _suppStream!;
  }

  DateTime get _todayStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day); // local midnight
  }

  @override
  void dispose() {
    _amount.dispose();
    _weight.dispose();
    super.dispose();
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  Future<void> _addWater() async {
    final oz = double.tryParse(_amount.text.trim());
    if (oz == null || oz <= 0) {
      setState(() => _error = 'Enter an amount in oz');
      return;
    }
    setState(() => _error = null);

    if (oz > kLargeWaterOz) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Large amount'),
          content: Text('Log ${_fmt(oz)} oz of water?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Log'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() => _busy = true);
    final String id;
    try {
      id = await db.waterEntryDao.add(widget.userId, oz, at: _atFor(null));
    } on EditWindowException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _notify(editWindowErrorText(e.error));
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _amount.clear();
    FocusScope.of(context).unfocus();
    _confirm('Logged ${_fmt(oz)} oz', () => db.waterEntryDao.undo([id]));
  }

  Future<void> _logSupplements(List<SupplementCount> rows) async {
    final picked =
        rows.where((r) => _ticked.contains(r.supplement.id)).toList();
    if (picked.isEmpty) return;
    setState(() => _logging = true);
    final List<String> ids;
    try {
      ids = await db.supplementEntryDao.logBatch(
          widget.userId, picked.map((r) => r.supplement.id).toList(),
          at: _atFor(_suppTime));
    } on EditWindowException catch (e) {
      if (!mounted) return;
      setState(() => _logging = false);
      _notify(editWindowErrorText(e.error));
      return;
    }
    if (!mounted) return;
    setState(() {
      _logging = false;
      _ticked.clear();
      _suppTime = null;
    });
    final msg = picked.length == 1
        ? 'Logged ${picked.first.supplement.name}'
        : 'Logged ${picked.length} supplements';
    _confirm(msg, () => db.supplementEntryDao.undo(ids));
  }

  Future<void> _logWeight() async {
    final lbs = double.tryParse(_weight.text.trim());
    if (lbs == null || lbs <= 0) {
      setState(() => _weightError = 'Enter a weight in lbs');
      return;
    }
    setState(() => _weightError = null);

    // G6: compare with the latest reading BEFORE today (not today's, which
    // a re-log replaces). No earlier reading -> no check.
    final at = _weightAt;
    final prior = await db.weightEntryDao
        .latestBefore(widget.userId, DateTime(at.year, at.month, at.day));
    if (!mounted) return;
    if (prior != null && (lbs - prior.weight).abs() > kWeightJumpLbs) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Check weight'),
          content: Text('Log ${fmtLbs(lbs)} lbs? '
              'Your last reading was ${fmtLbs(prior.weight)}.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Log'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() => _weighing = true);
    final WeightLogResult r;
    try {
      r = await db.weightEntryDao
          .log(widget.userId, lbs, at: _atFor(_weightTime));
    } on EditWindowException catch (e) {
      if (!mounted) return;
      setState(() => _weighing = false);
      _notify(editWindowErrorText(e.error));
      return;
    }
    if (!mounted) return;
    final dayWord = isSameLocalDay(at, DateTime.now())
        ? "today's"
        : "${dayChipLabel(DateTime(at.year, at.month, at.day), DateTime.now())}'s";
    setState(() {
      _weighing = false;
      _weightTime = null;
    });
    _weight.clear();
    FocusScope.of(context).unfocus();
    _confirm(
      r.replaced
          ? 'Updated $dayWord weight to ${fmtLbs(lbs)} lbs'
          : 'Logged ${fmtLbs(lbs)} lbs',
      () => db.weightEntryDao.undo(r),
    );
  }

  /// Shared confirmation + Undo (S4). Only the most recent action is
  /// undoable (G2): a new message replaces the previous one.
  void _confirm(String message, Future<void> Function() onUndo) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(message),
      duration: kUndoDuration,
      persist: false, // auto-dismiss even though it has an action
      action: SnackBarAction(label: 'Undo', onPressed: onUndo),
    ));
  }

  /// Plain message, no Undo (a refused fast action).
  void _notify(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(_isPastDay
              ? 'Quick log · ${dayChipLabel(_screenDay, DateTime.now())}'
              : 'Quick log')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _waterSection(context),
            _supplementsSection(context),
            _weightSection(context),
            FastingSection(
              userId: widget.userId,
              confirm: _confirm,
              notify: _notify,
            ),
          ],
        ),
      ),
    );
  }

  Widget _waterSection(BuildContext context) {
    return StreamBuilder<PerUserTarget?>(
      stream: db.perUserTargetsDao.watchTargets(widget.userId),
      builder: (context, tSnap) {
        final target = tSnap.data?.waterTarget;
        return StreamBuilder<double>(
          stream: db.waterEntryDao.watchDayTotal(widget.userId, _screenDay),
          builder: (context, wSnap) {
            final total = wSnap.data ?? 0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('Water',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const Spacer(),
                    Text(target != null
                        ? '${_fmt(total)} / ${_fmt(target)} oz'
                        : _isPastDay
                            ? '${_fmt(total)} oz'
                            : '${_fmt(total)} oz today'),
                  ],
                ),
                if (target != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: target > 0
                          ? (total / target).clamp(0.0, 1.0)
                          : 0.0,
                      minHeight: 8,
                      backgroundColor: Colors.black12,
                      valueColor: AlwaysStoppedAnimation<Color>(
                          Colors.green.shade400),
                    ),
                  ),
                ] else
                  // Untracked (FSD §3.1, D8): still logs; link to Settings.
                  TextButton(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SettingsScreen(
                            userId: widget.userId,
                            expand: SettingsScreen.sectionWater),
                      ),
                    ),
                    child: const Text('Set a water target'),
                  ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _amount,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _busy ? null : _addWater(),
                        decoration: InputDecoration(
                          labelText: 'Amount',
                          suffixText: 'oz',
                          errorText: _error,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: _busy ? null : _addWater,
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _supplementsSection(BuildContext context) {
    return StreamBuilder<List<SupplementCount>>(
      stream: _supplements,
      builder: (context, snap) {
        final rows = snap.data ?? const <SupplementCount>[];
        // G5: drop ticks for rows deleted / no longer active.
        final active = rows.map((r) => r.supplement.id).toSet();
        _ticked.removeWhere((id) => !active.contains(id));
        if (!snap.hasData) return const SizedBox.shrink();

        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        final n = _ticked.length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 24),
            const Divider(height: 1),
            const SizedBox(height: 16),
            const Text('Supplements',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 4),
            // Empty state (FSD §3.1, D8; Stage 4 O5): link to Settings with
            // the Supplements section open.
            if (rows.isEmpty) ...[
              Text('No supplements yet.', style: TextStyle(color: muted)),
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => SettingsScreen(
                        userId: widget.userId,
                        expand: SettingsScreen.sectionSupplements),
                  ),
                ),
                child: const Text('Add supplements'),
              ),
            ],
            ...rows.map((r) {
              final s = r.supplement;
              final st = supplementStatus(s, r.count);
              final type =
                  s.type == SupplementType.dailyTarget ? 'Daily' : 'As needed';
              return CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                controlAffinity: ListTileControlAffinity.leading,
                value: _ticked.contains(s.id),
                // Done rows stay tickable (D5).
                onChanged: _logging
                    ? null
                    : (v) => setState(() =>
                        v == true ? _ticked.add(s.id) : _ticked.remove(s.id)),
                title: Text(s.name,
                    style: st.done ? TextStyle(color: muted) : null),
                subtitle: Text('$type · ${st.label}',
                    style: TextStyle(color: muted)),
              );
            }),
            if (rows.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  _timeButton(_suppAt, _suppTime == null,
                      (t) => setState(() => _suppTime = t)),
                  const Spacer(),
                  FilledButton(
                    onPressed: (n == 0 || _logging)
                        ? null
                        : () => _logSupplements(rows),
                    child: Text(n == 0 ? 'Log' : 'Log ($n)'),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  /// Slice 5 time option button: "Now" (or the pre-set day's default) until
  /// a time is picked; opens the shared window picker.
  Widget _timeButton(
      DateTime at, bool isDefault, ValueChanged<DateTime> onPicked) {
    final label = isDefault && !_isPastDay ? 'Now' : fmtDayClock(at);
    return TextButton.icon(
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      onPressed: () async {
        final t = await pickEntryTime(
          context,
          title: 'Logged at',
          confirmLabel: 'OK',
          initial: at,
          validate: (t, now) {
            final e = checkNewTime(t, now);
            return e == null ? null : editWindowErrorText(e);
          },
        );
        if (t != null && mounted) onPicked(t);
      },
      icon: const Icon(Icons.schedule, size: 18),
      label: Text(label),
    );
  }

  /// Weight (Slice 4 FSD §3.2): header = today's reading, else the latest
  /// reading + its date; typed lbs + Log. Slice 5: time option below.
  Widget _weightSection(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return StreamBuilder<List<WeightEntry>>(
      stream: _weights,
      builder: (context, snap) {
        final readings = snap.data ?? const <WeightEntry>[];
        final latest = readings.isEmpty ? null : readings.last;
        final String header;
        final at = _weightAt;
        final atDay = DateTime(at.year, at.month, at.day);
        if (!isSameLocalDay(at, DateTime.now())) {
          // Slice 5: logging for a past day — show that day's reading (a
          // new log there replaces it, CG-1).
          final label = dayChipLabel(atDay, DateTime.now());
          final onDay = readings
              .where((r) => isSameLocalDay(r.entryTimestamp, at))
              .toList();
          header = onDay.isEmpty
              ? 'No reading on $label'
              : '${fmtLbs(onDay.last.weight)} lbs on $label';
        } else if (latest == null) {
          header = 'No readings yet';
        } else if (isSameLocalDay(latest.entryTimestamp, DateTime.now())) {
          header = '${fmtLbs(latest.weight)} lbs today';
        } else {
          header = 'Last: ${fmtLbs(latest.weight)} lbs · '
              '${fmtReadingDate(latest.entryTimestamp)}';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 24),
            const Divider(height: 1),
            const SizedBox(height: 16),
            Row(
              children: [
                const Text('Weight',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const Spacer(),
                Text(header,
                    style: latest == null ? TextStyle(color: muted) : null),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _weight,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _weighing ? null : _logWeight(),
                    decoration: InputDecoration(
                      labelText: 'Weight',
                      suffixText: 'lbs',
                      errorText: _weightError,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _weighing ? null : _logWeight,
                  child: const Text('Log'),
                ),
              ],
            ),
            _timeButton(_weightAt, _weightTime == null,
                (t) => setState(() => _weightTime = t)),
          ],
        );
      },
    );
  }
}
