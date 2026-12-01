import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/sync/outbox.dart';
import 'package:calorie_tracking_app/features/history/history_data.dart';
import 'package:calorie_tracking_app/features/history/history_entries.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

/// Slice 4 FSD §3.5 — History tab. Continuous scroll, most-recent-first,
/// last 7 days; "Load 7 more days" extends the range (H1). Read-only.
/// Stage 4b compact headers · 4c expand · 4d entries · 4e markers.
class HistoryScreen extends StatefulWidget {
  final String userId;
  const HistoryScreen({super.key, required this.userId});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen>
    with WidgetsBindingObserver {
  int _days = kHistoryPageDays;

  /// Days whose header is expanded (H2). Survives load-more.
  final Set<DateTime> _expanded = {};
  late DateTime _today;
  late Stream<List<FoodEntry>> _food;
  late Stream<List<WaterEntry>> _water;
  late Stream<List<SupplementTaking>> _supps;
  late Stream<List<WeightEntry>> _weights;
  late final Stream<PerUserTarget?> _targets =
      db.perUserTargetsDao.watchTargets(widget.userId);

  /// H5 cloud-off marker: ids still in the outbox (decided 2026-12-01).
  late final Stream<Set<String>> _pending = watchPendingEntityIds(db);

  DateTime get _from => historyFrom(_today, _days);

  /// Streams are held in state and rebuilt only when the range changes
  /// (load more, or the day rolls over), so rebuilds don't re-subscribe.
  void _openStreams() {
    _today = dayOf(DateTime.now());
    final from = _from, to = addDays(_today, 1);
    final u = widget.userId;
    _food = db.foodEntryDao.watchEntriesInRange(u, from, to);
    _water = db.waterEntryDao.watchEntriesInRange(u, from, to);
    _supps = db.supplementEntryDao.watchEntriesInRange(u, from, to);
    _weights = db.weightEntryDao.watchEntriesInRange(u, from, to);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openStreams();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Day rollover (criterion 10): on resume, re-anchor if the date changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        dayOf(DateTime.now()) != _today) {
      setState(_openStreams);
    }
  }

  void _loadMore() => setState(() {
        _days += kHistoryPageDays;
        _openStreams();
      });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Set<String>>(
      stream: _pending,
      builder: (context, pSnap) => StreamBuilder<PerUserTarget?>(
      stream: _targets,
      builder: (context, tSnap) => StreamBuilder<List<FoodEntry>>(
        stream: _food,
        builder: (context, fSnap) => StreamBuilder<List<WaterEntry>>(
          stream: _water,
          builder: (context, wSnap) =>
              StreamBuilder<List<SupplementTaking>>(
            stream: _supps,
            builder: (context, sSnap) => StreamBuilder<List<WeightEntry>>(
              stream: _weights,
              builder: (context, kSnap) {
                final days = buildHistoryDays(
                  from: _from,
                  today: _today,
                  food: fSnap.data ?? const [],
                  water: wSnap.data ?? const [],
                  supplements: sSnap.data ?? const [],
                  weights: kSnap.data ?? const [],
                );
                return _list(
                    context, days, tSnap.data, pSnap.data ?? const {});
              },
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _list(BuildContext context, List<HistoryDay> days,
      PerUserTarget? t, Set<String> pending) {
    return ListView.builder(
      // Bottom padding clears the two stacked log FABs.
      padding: const EdgeInsets.only(bottom: 160),
      itemCount: days.length + 1,
      itemBuilder: (context, i) {
        if (i == days.length) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: OutlinedButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.expand_more),
                label: const Text('Load 7 more days'),
              ),
            ),
          );
        }
        final d = days[i];
        return _DayHeader(
          day: d,
          targets: t,
          today: _today,
          pending: pending,
          expanded: _expanded.contains(d.day),
          onTap: () => setState(() => _expanded.contains(d.day)
              ? _expanded.remove(d.day)
              : _expanded.add(d.day)),
        );
      },
    );
  }
}

class _DayHeader extends StatelessWidget {
  final HistoryDay day;
  final PerUserTarget? targets;
  final DateTime today;
  final Set<String> pending;
  final bool expanded;
  final VoidCallback onTap;
  const _DayHeader({
    required this.day,
    required this.targets,
    required this.today,
    required this.pending,
    required this.expanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: Text(historyDayLabel(day.day, today),
              style: text.titleMedium),
          subtitle: Text(
            compactHeader(day, targets, today),
            style: day.input.counted
                ? null
                : TextStyle(color: scheme.onSurfaceVariant),
          ),
          trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          onTap: onTap,
        ),
        if (expanded) _ExpandedTotals(day: day, targets: targets, today: today),
        DayEntries(day: day, pending: pending),
        const Divider(height: 1),
      ],
    );
  }
}

/// H2 expanded totals under a day header.
class _ExpandedTotals extends StatelessWidget {
  final HistoryDay day;
  final PerUserTarget? targets;
  final DateTime today;
  const _ExpandedTotals(
      {required this.day, required this.targets, required this.today});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = expandedTotals(day, targets, today);
    if (lines.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text('Nothing logged',
            style: TextStyle(color: scheme.onSurfaceVariant)),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        children: [
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 110, child: Text(l.label)),
                  Expanded(child: Text(l.value)),
                  SizedBox(
                    width: 24,
                    child: l.met == null
                        ? null
                        : Icon(
                            l.met! ? Icons.check : Icons.close,
                            size: 18,
                            color: l.met!
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
