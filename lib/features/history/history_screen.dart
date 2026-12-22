import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/data/sync/outbox.dart';
import 'package:calorie_tracking_app/features/editing/edit_format.dart'
    show dayChipLabel;
import 'package:calorie_tracking_app/features/editing/edit_window.dart';
import 'package:calorie_tracking_app/features/entry/entry_screen.dart';
import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/history/history_data.dart';
import 'package:calorie_tracking_app/features/history/history_entries.dart';
import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:calorie_tracking_app/features/quicklog/quick_log_screen.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';

/// Slice 4 FSD §3.5 — History tab. Continuous scroll, most-recent-first,
/// last 7 days; "Load 7 more days" extends the range (H1). Slice 5: rows
/// inside the editable window expand to Edit / Delete (history_entries), and
/// an expanded day inside the window offers "Add to this day" (§3.2).
/// Stage 4b compact headers · 4c expand · 4d entries · 4e markers.
class HistoryScreen extends StatefulWidget {
  final String userId;

  /// G7: a day to load back to, scroll to and briefly highlight (set by
  /// Trends Month best / worst tap). Cleared to null once handled.
  final ValueNotifier<DateTime?>? jumpTo;

  const HistoryScreen({super.key, required this.userId, this.jumpTo});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen>
    with WidgetsBindingObserver {
  int _days = kHistoryPageDays;

  /// Days whose header is expanded (H2). Survives load-more.
  final Set<DateTime> _expanded = {};

  /// G7: one key per day header, so a jump can scroll to it.
  final Map<DateTime, GlobalKey> _dayKeys = {};
  GlobalKey _keyFor(DateTime d) => _dayKeys.putIfAbsent(d, GlobalKey.new);

  /// G7: header briefly highlighted after a jump.
  DateTime? _highlight;
  static const _highlightFor = Duration(seconds: 2);
  late DateTime _today;
  late Stream<List<FoodEntry>> _food;
  late Stream<List<WaterEntry>> _water;
  late Stream<List<SupplementTaking>> _supps;
  late Stream<List<WeightEntry>> _weights;
  late Stream<List<FastPeriod>> _fasts;
  late final Stream<PerUserTarget?> _targets = db.perUserTargetsDao
      .watchTargets(widget.userId);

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
    _fasts = db.fastPeriodDao.watchOverlapping(u, from, to);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openStreams();
    widget.jumpTo?.addListener(_onJump);
    // A jump may already be waiting (History built after the tap).
    if (widget.jumpTo?.value != null) _onJump();
  }

  @override
  void dispose() {
    widget.jumpTo?.removeListener(_onJump);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// G7: extend the range back to the day if needed, then scroll to its
  /// header once it's laid out and highlight it briefly.
  void _onJump() {
    final target = widget.jumpTo?.value;
    if (target == null) return;
    final day = dayOf(target);
    widget.jumpTo!.value = null;
    setState(() {
      if (dayOf(DateTime.now()) != _today) _openStreams();
      final days = historyDaysToReach(_today, day, _days);
      if (days != _days) {
        _days = days;
        _openStreams();
      }
      _highlight = day;
    });
    _scrollTo(day, attempts: 10);
    Future.delayed(_highlightFor, () {
      if (mounted && _highlight == day) setState(() => _highlight = null);
    });
  }

  /// The day's header exists once the new range's streams have delivered;
  /// retry over a few frames until it does.
  void _scrollTo(DateTime day, {required int attempts}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _dayKeys[day]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      } else if (attempts > 0) {
        Future.delayed(
          const Duration(milliseconds: 50),
          () => _scrollTo(day, attempts: attempts - 1),
        );
      }
    });
  }

  /// Day rollover (criterion 10): on resume, re-anchor if the date changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && dayOf(DateTime.now()) != _today) {
      setState(_openStreams);
    }
  }

  void _loadMore() => setState(() {
    _days += kHistoryPageDays;
    _openStreams();
  });

  /// Slice 5 §3.2: choose Log food or Quick log, opened pre-set to [day].
  /// The DAOs re-check the window, so a day that ages out is still refused.
  Future<void> _addToDay(DateTime day) async {
    final screen = await showModalBottomSheet<Widget>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Add to ${dayChipLabel(day, DateTime.now())}',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Log food'),
              onTap: () => Navigator.of(
                ctx,
              ).pop(EntryScreen(userId: widget.userId, day: day)),
            ),
            ListTile(
              leading: const Icon(Icons.water_drop_outlined),
              title: const Text('Quick log'),
              onTap: () => Navigator.of(
                ctx,
              ).pop(QuickLogScreen(userId: widget.userId, day: day)),
            ),
          ],
        ),
      ),
    );
    if (screen == null || !mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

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
            builder: (context, wSnap) => StreamBuilder<List<SupplementTaking>>(
              stream: _supps,
              builder: (context, sSnap) => StreamBuilder<List<WeightEntry>>(
                stream: _weights,
                builder: (context, kSnap) => StreamBuilder<List<FastPeriod>>(
                  stream: _fasts,
                  builder: (context, xSnap) {
                    final days = buildHistoryDays(
                      from: _from,
                      today: _today,
                      food: fSnap.data ?? const [],
                      water: wSnap.data ?? const [],
                      supplements: sSnap.data ?? const [],
                      weights: kSnap.data ?? const [],
                      fasts: spansOf(xSnap.data ?? const []),
                    );
                    return _list(
                      context,
                      days,
                      tSnap.data,
                      pSnap.data ?? const {},
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    List<HistoryDay> days,
    PerUserTarget? t,
    Set<String> pending,
  ) {
    // Built eagerly (not ListView.builder) so a G7 jump can find any day's
    // header to scroll to; History spans tens of days, so this is cheap.
    Widget item(int i) {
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
        key: _keyFor(d.day),
        highlighted: _highlight == d.day,
        day: d,
        targets: t,
        today: _today,
        pending: pending,
        expanded: _expanded.contains(d.day),
        onTap: () => setState(
          () => _expanded.contains(d.day)
              ? _expanded.remove(d.day)
              : _expanded.add(d.day),
        ),
        onAdd: () => _addToDay(d.day),
      );
    }

    return ListView(
      // Bottom padding clears the two stacked log FABs.
      padding: const EdgeInsets.only(bottom: 160),
      children: [for (var i = 0; i <= days.length; i++) item(i)],
    );
  }
}

class _DayHeader extends StatelessWidget {
  final HistoryDay day;
  final PerUserTarget? targets;
  final DateTime today;
  final Set<String> pending;
  final bool expanded;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback onAdd;
  const _DayHeader({
    super.key,
    this.highlighted = false,
    required this.day,
    required this.targets,
    required this.today,
    required this.pending,
    required this.expanded,
    required this.onTap,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 400),
          color: highlighted ? scheme.primaryContainer : Colors.transparent,
          child: ListTile(
            title: Text(
              historyDayLabel(day.day, today),
              style: text.titleMedium,
            ),
            subtitle: Text(
              compactHeader(day, targets, today),
              style: day.input.counted
                  ? null
                  : TextStyle(color: scheme.onSurfaceVariant),
            ),
            trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            onTap: onTap,
          ),
        ),
        if (expanded) _ExpandedTotals(day: day, targets: targets, today: today),
        if (expanded && inEditWindow(day.day, DateTime.now()))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add),
                label: const Text('Add to this day'),
              ),
            ),
          ),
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
  const _ExpandedTotals({
    required this.day,
    required this.targets,
    required this.today,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lines = expandedTotals(day, targets, today);
    if (lines.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Text(
          'Nothing logged',
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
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
