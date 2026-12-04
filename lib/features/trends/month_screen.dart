import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/data/daos/supplement_entry_dao.dart';
import 'package:calorie_tracking_app/features/fasting/fast_days.dart';
import 'package:calorie_tracking_app/features/fasting/fast_format.dart';
import 'package:calorie_tracking_app/features/stats/day_stats.dart';
import 'package:calorie_tracking_app/features/trends/month_data.dart';
import 'package:calorie_tracking_app/features/trends/month_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

/// Slice 4 FSD §3.7 (T3) — Trends Month. ‹ › by calendar month.
/// Order: headline composite + best / worst → weight block → per-metric
/// table → supplements → fasting line (Stage 6e). Stage 5e.
/// [onOpenDay] = best / worst-day tap → History (G7, wired in 5f).
class MonthScreen extends StatefulWidget {
  final String userId;
  final void Function(DateTime day)? onOpenDay;
  const MonthScreen({super.key, required this.userId, this.onOpenDay});

  @override
  State<MonthScreen> createState() => _MonthScreenState();
}

class _MonthScreenState extends State<MonthScreen>
    with WidgetsBindingObserver {
  late DateTime _today;
  late DateTime _month;
  late Stream<List<FoodEntry>> _food;
  late Stream<List<WaterEntry>> _water;
  late Stream<List<SupplementTaking>> _supps;
  late Stream<List<WeightEntry>> _weights;
  late Stream<List<FastPeriod>> _fasts;
  late final Stream<PerUserTarget?> _targets =
      db.perUserTargetsDao.watchTargets(widget.userId);
  late final Stream<List<TrackedSupplement>> _active =
      db.trackedSupplementDao.watchActive(widget.userId);

  void _openStreams() {
    final u = widget.userId;
    final from = _month, to = addMonths(_month, 1);
    _food = db.foodEntryDao.watchEntriesInRange(u, from, to);
    _water = db.waterEntryDao.watchEntriesInRange(u, from, to);
    _weights = db.weightEntryDao.watchEntriesInRange(u, from, to);
    _supps = db.supplementEntryDao.watchEntriesInRange(u, from, to);
    _fasts = db.fastPeriodDao.watchOverlapping(u, from, to);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _today = dayOf(DateTime.now());
    _month = monthStartOf(_today);
    _openStreams();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Day rollover: re-anchor on resume; follow the current month.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final now = dayOf(DateTime.now());
    if (state != AppLifecycleState.resumed || now == _today) return;
    setState(() {
      final wasCurrent = _month == monthStartOf(_today);
      _today = now;
      if (wasCurrent) _month = monthStartOf(now);
      _openStreams();
    });
  }

  void _shift(int months) => setState(() {
        _month = addMonths(_month, months);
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
                  final month = buildMonth(
                    monthStart: _month,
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
                  );
                  return _body(
                      context, month, monthFasting(spans, _month, now));
                },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, MonthData m, MonthFasting fasting) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget section(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
          child: Text(title, style: text.titleSmall),
        );
    Widget pickTile(String label, DayPick p) => ListTile(
          dense: true,
          title: Text(pickLine(label, p)),
          trailing: widget.onOpenDay == null
              ? null
              : const Icon(Icons.chevron_right),
          onTap: widget.onOpenDay == null
              ? null
              : () => widget.onOpenDay!(p.day),
        );

    return ListView(
      // Bottom padding clears the two stacked log FABs.
      padding: const EdgeInsets.only(bottom: 160),
      children: [
        // Header: ‹ November 2026 ›
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _shift(-1),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(monthLabel(m.monthStart), style: text.titleMedium),
                    if (m.isCurrentMonth)
                      Text('This month', style: text.bodySmall),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                icon: const Icon(Icons.chevron_right),
                onPressed: m.isCurrentMonth ? null : () => _shift(1),
              ),
            ],
          ),
        ),

        // 1. Headline composite + best / worst.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            m.metrics.isEmpty ? 'No targets set' : monthHeadline(m),
            style: m.metrics.isEmpty
                ? TextStyle(color: scheme.onSurfaceVariant)
                : text.titleLarge,
          ),
        ),
        if (m.best != null) pickTile('Best', m.best!),
        if (m.worst != null) pickTile('Worst', m.worst!),
        const Divider(height: 24),

        // 2. Weight block.
        if (!m.weight.isEmpty || m.weight.target != null) ...[
          section(m.weight.target == null
              ? 'Weight'
              : 'Weight · target ${fmtLbs(m.weight.target!)} lbs'),
          if (m.weight.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('No readings this month',
                  style: TextStyle(color: scheme.onSurfaceVariant)),
            )
          else ...[
            _kv(context, 'First',
                '${fmtReadingDate(m.weight.first!.at)} · ${fmtLbs(m.weight.first!.lbs)} lbs'),
            _kv(context, 'Last',
                '${fmtReadingDate(m.weight.last!.at)} · ${fmtLbs(m.weight.last!.lbs)} lbs'),
            _kv(context, 'Net change',
                m.weight.net == null ? kDash : signedLbs(m.weight.net!)),
            _kv(context, 'Average', '${fmtLbs(m.weight.average!)} lbs'),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 16, 0),
              child: _MonthWeightChart(month: m),
            ),
          ],
        ],

        // 3. Per-metric table.
        if (m.metrics.isNotEmpty) ...[
          section('By metric'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _MetricTable(month: m),
          ),
        ],

        // 4. Supplements (shown, not scored).
        if (m.supplements.isNotEmpty) ...[
          section('Supplements'),
          for (final s in m.supplements)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
              child: Text(supplementMonthLine(s)),
            ),
        ],

        // 5. Fasting line (F5) — includes today; shown when any fast.
        if (!fasting.isEmpty) ...[
          section('Fasting'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(monthFastingLine(fasting)),
          ),
        ],
      ],
    );
  }

  Widget _kv(BuildContext context, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        child: Row(
          children: [
            SizedBox(width: 96, child: Text(k)),
            Expanded(child: Text(v)),
          ],
        ),
      );
}

/// Average · days hit · attainment per scored metric.
class _MetricTable extends StatelessWidget {
  final MonthData month;
  const _MetricTable({required this.month});

  @override
  Widget build(BuildContext context) {
    final head = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    Widget cell(String s, {TextStyle? style}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(s, style: style),
        );
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(1.1),
        1: FlexColumnWidth(1.4),
        2: FlexColumnWidth(0.8),
        3: FlexColumnWidth(1.2),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [
          cell('', style: head),
          cell('Avg', style: head),
          cell('Days hit', style: head),
          cell('Attainment', style: head),
        ]),
        for (final s in month.metrics)
          TableRow(children: [
            cell(s.label),
            cell(metricAverage(s)),
            cell(metricDaysHit(s)),
            cell(metricAttainment(s)),
          ]),
      ],
    );
  }
}

/// Monthly weight chart: readings + target line (no 7-day avg, §3.7).
class _MonthWeightChart extends StatelessWidget {
  final MonthData month;
  const _MonthWeightChart({required this.month});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    final w = month.weight;
    final start = month.monthStart;
    final n = calendarDaysBetween(start, addMonths(start, 1));
    final ys = [
      ...w.readings.map((r) => r.lbs),
      if (w.target != null) w.target!,
    ];
    final lo = ys.reduce(math.min), hi = ys.reduce(math.max);
    final pad = math.max(1.0, (hi - lo) * 0.15);
    final spots = [
      for (final r in w.readings)
        FlSpot(calendarDaysBetween(start, r.at).toDouble(), r.lbs),
    ];
    return SizedBox(
      height: 140,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: (n - 1).toDouble(),
          minY: (lo - pad).floorToDouble(),
          maxY: (hi + pad).ceilToDouble(),
          lineTouchData: const LineTouchData(enabled: false),
          gridData: const FlGridData(drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (v, meta) => v == meta.max || v == meta.min
                    ? const SizedBox.shrink()
                    : Text(v.toStringAsFixed(0), style: small),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: 7,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (v != i || i >= n) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('${start.month}/${i + 1}', style: small),
                  );
                },
              ),
            ),
          ),
          extraLinesData: ExtraLinesData(horizontalLines: [
            if (w.target != null)
              HorizontalLine(
                y: w.target!,
                color: Colors.green.shade600,
                strokeWidth: 1.5,
                dashArray: [6, 4],
              ),
          ]),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              color: scheme.primary.withValues(alpha: 0.4),
              barWidth: 1.5,
              dotData: FlDotData(
                getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                  radius: 3.5,
                  color: scheme.primary,
                  strokeWidth: 0,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
