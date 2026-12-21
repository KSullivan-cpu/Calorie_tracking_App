import 'dart:async';

import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/fast_period_dao.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/fasting/fast_rules.dart';
import 'package:calorie_tracking_app/features/fasting/fast_time_dialog.dart';

/// Quick log Fasting section (Slice 4 FSD §3.2, F2–F3). Not fasting → Start
/// fast; fasting → "Fasting since …" + End fast. Auto-commit + Undo on the
/// shared confirmation (degraded loop, Slice 3 D4). [confirm] is the Quick
/// log screen's shared SnackBar, so only the latest action is undoable (G2).
class FastingSection extends StatefulWidget {
  final String userId;
  final void Function(String message, Future<void> Function() onUndo) confirm;
  final void Function(String message) notify;

  const FastingSection({
    super.key,
    required this.userId,
    required this.confirm,
    required this.notify,
  });

  @override
  State<FastingSection> createState() => _FastingSectionState();
}

class _FastingSectionState extends State<FastingSection> {
  late final Stream<FastPeriod?> _running = db.fastPeriodDao.watchRunning(
    widget.userId,
  );
  bool _busy = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Keep the elapsed time on the running line current.
    _tick = Timer.periodic(
      const Duration(seconds: 30),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    DateTime? initial;
    while (true) {
      final t = await pickFastTime(
        context,
        title: 'Fast started at',
        confirmLabel: 'Start',
        initial: initial,
        validate: checkPickedTime,
      );
      if (t == null || !mounted) return;
      initial = t;

      setState(() => _busy = true);
      try {
        final r = await db.fastPeriodDao.start(widget.userId, t);
        if (!mounted) return;
        switch (r) {
          case FastStarted(:final undo):
            widget.confirm('Fast started', () => db.fastPeriodDao.undo(undo));
            return;
          case FastOverlapsLast(:final last):
            // LG-3: Yes reopens the last fast; Cancel returns to the picker.
            final resume = await _askResume();
            if (!mounted) return;
            if (resume == true) {
              final u = await db.fastPeriodDao.resume(widget.userId, last.id);
              widget.confirm('Fast resumed', () => db.fastPeriodDao.undo(u));
              return;
            }
        }
      } on FastRuleException catch (e) {
        widget.notify(fastErrorText(e.error));
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<bool?> _askResume() => showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Overlaps your last fast'),
      content: const Text('This overlaps your last fast — resume it instead?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Resume'),
        ),
      ],
    ),
  );

  Future<void> _end(FastPeriod running) async {
    final start = running.entryTimestamp;
    final t = await pickFastTime(
      context,
      title: 'Fast ended at',
      confirmLabel: 'End',
      validate: (t, now) => checkEnd(t, start, now),
    );
    if (t == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final u = await db.fastPeriodDao.end(widget.userId, t);
      if (!mounted) return;
      widget.confirm(
        'Fast ended · ${fmtFastDuration(t.difference(start))}',
        () => db.fastPeriodDao.undo(u),
      );
    } on FastRuleException catch (e) {
      widget.notify(fastErrorText(e.error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return StreamBuilder<FastPeriod?>(
      stream: _running,
      builder: (context, snap) {
        final running = snap.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 24),
            const Divider(height: 1),
            const SizedBox(height: 16),
            const Text(
              'Fasting',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    running == null
                        ? 'Not fasting'
                        : fastingSinceLine(
                            running.entryTimestamp,
                            DateTime.now(),
                          ),
                    style: running == null ? TextStyle(color: muted) : null,
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  // Not `hasData`: "not fasting" arrives as null data.
                  onPressed:
                      _busy || snap.connectionState == ConnectionState.waiting
                      ? null
                      : running == null
                      ? _start
                      : () => _end(running),
                  child: Text(running == null ? 'Start fast' : 'End fast'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
