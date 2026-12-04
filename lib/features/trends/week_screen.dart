import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/trends/week_charts.dart';
import 'package:calorie_tracking_app/features/trends/week_data.dart';
import 'package:calorie_tracking_app/features/trends/week_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

/// Slice 4 FSD §3.6 — Trends Week. ‹ › by calendar week (Mon–Sun); the
/// current week shows 7 columns, future days blank. Stage 5b: header +
/// scorecard. 5c: stacked charts, weight chart, supplement grid.
class WeekScreen extends StatefulWidget {
  final String userId;
  const WeekScreen({super.key, required this.userId});

  @override
  State<WeekScreen> createState() => _WeekScreenState();
}

class _WeekScreenState extends State<WeekScreen> with WidgetsBindingObserver {
  late DateTime _today;
  late DateTime _weekStart;
  late Stream<List<FoodEntry>> _food;
  late Stream<List<WaterEntry>> _water;
  late Stream<List<SupplementTaking>> _supps;
  late Stream<List<WeightEntry>> _weights;
  late Stream<List<FastPeriod>> _fasts;
  late final Stream<PerUserTarget?> _targets =
      db.perUserTargetsDao.watchTargets(widget.userId);
  late final Stream<List<TrackedSupplement>> _active =
      db.trackedSupplementDao.watchActive(widget.userId);

  /// Streams held in State; reopened only when the week or day changes.
  /// Food / water / weight read 6 days before Monday for the average lines.
  void _openStreams() {
    final u = widget.userId;
    final from = weekReadFrom(_weekStart);
    final to = addDays(_weekStart, kWeekDays);
    _food = db.foodEntryDao.watchEntriesInRange(u, from, to);
    _water = db.waterEntryDao.watchEntriesInRange(u, from, to);
    _weights = db.weightEntryDao.watchEntriesInRange(u, from, to);
    _supps = db.supplementEntryDao.watchEntriesInRange(u, _weekStart, to);
    // Same read window as food: the calorie average line needs full
    // fasting days back to 6 days before Monday.
    _fasts = db.fastPeriodDao.watchOverlapping(u, from, to);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _today = dayOf(DateTime.now());
    _weekStart = weekStartOf(_today);
    _openStreams();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Day rollover (criterion 10): re-anchor on resume. If the current week
  /// was showing, follow it into the new week.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final now = dayOf(DateTime.now());
    if (state != AppLifecycleState.resumed || now == _today) return;
    setState(() {
      final wasCurrent = _weekStart == weekStartOf(_today);
      _today = now;
      if (wasCurrent) _weekStart = weekStartOf(now);
      _openStreams();
    });
  }

  void _shift(int weeks) => setState(() {
        _weekStart = addDays(_weekStart, weeks * kWeekDays);
        _openStreams();
      });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PerUserTarget?>(
      stream: _targets,
      builder: (context, tSnap) => StreamBuilder<List<TrackedSupplement>>(
        stream: _active,
        builder: (context, aSnap) => StreamBuilder<List<FoodEntry>>(
          stream: _food,
          builder: (context, fSnap) => StreamBuilder<List<WaterEntry>>(
            stream: _water,
            builder: (context, wSnap) =>
                StreamBuilder<List<SupplementTaking>>(
              stream: _supps,
              builder: (context, sSnap) => StreamBuilder<List<WeightEntry>>(
                stream: _weights,
                builder: (context, kSnap) => StreamBuilder<List<FastPeriod>>(
                stream: _fasts,
                builder: (context, xSnap) {
                  final spans = spansOf(xSnap.data ?? const []);
                  final now = DateTime.now();
                  final week = buildWeek(
                    weekStart: _weekStart,
                    days: groupByDay(
                        fSnap.data ?? const [], wSnap.data ?? const []),
                    targets: tSnap.data,
                    weights: [
                      for (final r in kSnap.data ?? const <WeightEntry>[])
                        WeightPoint(r.entryTimestamp, r.weight),
                    ],
                    supplements: sSnap.data ?? const [],
                    activeSupplements: aSnap.data ?? const [],
                    today: _today,
                    fullFastDays: fullFastDays(spans, now),
                    fastDays: fastDays(spans, now),
                  );
                  return _body(context, week);
                },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, WeekData week) {
    return ListView(
      // Bottom padding clears the two stacked log FABs.
      padding: const EdgeInsets.only(bottom: 160),
      children: [
        _WeekHeader(
          week: week,
          today: _today,
          onPrev: () => _shift(-1),
          onNext: week.isCurrentWeek ? null : () => _shift(1),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: _Scorecard(week: week, today: _today),
        ),
        // T2 stacked charts (5c): one per tracked metric, then weight,
        // then the supplement grid.
        const Divider(height: 1),
        if (week.charts.isNotEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: WeekChartKey(),
          ),
        for (var i = 0; i < week.charts.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 16, 0),
            child: WeekMetricChart(
              week: week,
              series: week.charts[i],
              cells: week.scorecard[i].cells,
            ),
          ),
        if (week.weight.hasReadings || week.weight.target != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 20, 16, 0),
            child: WeekWeightChart(week: week),
          ),
        if (week.supplements.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
            child: WeekSupplementGrid(
              week: week,
              labelWidth: 128,
              cell: (c) => _cell(context, c),
              dayHead: (i) => _dayHead(context, week, _today, i),
            ),
          ),
      ],
    );
  }
}

class _WeekHeader extends StatelessWidget {
  final WeekData week;
  final DateTime today;
  final VoidCallback onPrev;
  final VoidCallback? onNext;
  const _WeekHeader({
    required this.week,
    required this.today,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rel = weekRelative(week.weekStart, today);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous week',
            icon: const Icon(Icons.chevron_left),
            onPressed: onPrev,
          ),
          Expanded(
            child: Column(
              children: [
                Text(weekRange(week.weekStart), style: text.titleMedium),
                if (rel != null) Text(rel, style: text.bodySmall),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Next week',
            icon: const Icon(Icons.chevron_right),
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// Column head: weekday initial + date; today bold in the accent colour.
/// A fasting day gets a small dot underneath (F4, decided 2026-12-03).
Widget _dayHead(BuildContext context, WeekData week, DateTime today, int i) {
  final scheme = Theme.of(context).colorScheme;
  final d = week.days[i];
  final isToday = d == dayOf(today);
  final style = Theme.of(context).textTheme.bodySmall?.copyWith(
        fontWeight: isToday ? FontWeight.bold : null,
        color: isToday ? scheme.primary : null,
      );
  return Column(
    children: [
      Text(kWeekdayInitials[i], style: style),
      Text('${d.day}', style: style),
      SizedBox(
        height: 10,
        child: week.fasting[i]
            ? Semantics(
                label: 'Fasting',
                child: Text('•',
                    style: TextStyle(color: scheme.tertiary, height: 1)),
              )
            : null,
      ),
    ],
  );
}

/// ✓ met · ✗ missed (neutral grey) · "·" no data · "…" in progress ·
/// blank future (decided 2026-12-01).
Widget _cell(BuildContext context, CellState s) {
  final scheme = Theme.of(context).colorScheme;
  final Widget child = switch (s) {
    CellState.met => Icon(Icons.check, size: 18, color: scheme.primary),
    CellState.missed =>
      Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
    CellState.noData =>
      Text('·', style: TextStyle(color: scheme.onSurfaceVariant)),
    CellState.inProgress =>
      Text('…', style: TextStyle(color: scheme.onSurfaceVariant)),
    CellState.future => const SizedBox.shrink(),
  };
  return SizedBox(height: 28, child: Center(child: child));
}

/// T1 scorecard: rows = scored metrics, columns = Mon–Sun.
class _Scorecard extends StatelessWidget {
  final WeekData week;
  final DateTime today;
  const _Scorecard({required this.week, required this.today});

  static const double _labelWidth = 96;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (week.scorecard.isEmpty) {
      return Text('No targets set',
          style: TextStyle(color: scheme.onSurfaceVariant));
    }
    return Table(
      columnWidths: const {0: FixedColumnWidth(_labelWidth)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [
          const SizedBox.shrink(),
          for (var i = 0; i < kWeekDays; i++) _dayHead(context, week, today, i),
        ]),
        for (final row in week.scorecard)
          TableRow(children: [
            Text(row.label, overflow: TextOverflow.ellipsis),
            for (final c in row.cells) _cell(context, c),
          ]),
      ],
    );
  }
}
