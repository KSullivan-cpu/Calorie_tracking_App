import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/core/bootstrap.dart';
import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

/// Weight chart (Slice 4 FSD §3.3, W9): full screen, view-only. Fixed
/// 90-day window ending today: readings as points, target line (if set),
/// 7-day rolling-average line. "Start · Now · change" text above.
class WeightChartScreen extends StatelessWidget {
  final String userId;
  const WeightChartScreen({super.key, required this.userId});

  static const int windowDays = 90;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Weight')),
      body: SafeArea(
        top: false,
        child: StreamBuilder<PerUserTarget?>(
          stream: db.perUserTargetsDao.watchTargets(userId),
          builder: (context, tSnap) => StreamBuilder<List<WeightEntry>>(
            stream: db.weightEntryDao.watchAll(userId),
            builder: (context, wSnap) {
              if (!wSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final points = [
                for (final r in wSnap.data!) WeightPoint(r.entryTimestamp, r.weight)
              ];
              return _Body(points: points, target: tSnap.data?.weightTarget);
            },
          ),
        ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final List<WeightPoint> points;
  final double? target;
  const _Body({required this.points, this.target});

  static String _signed(double d) {
    if (d.abs() < 0.05) return '0.0';
    return d < 0 ? '−${fmtLbs(-d)}' : '+${fmtLbs(d)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final today = localDay(DateTime.now());
    const n = WeightChartScreen.windowDays;
    final start = DateTime(today.year, today.month, today.day - (n - 1));
    DateTime dayAt(int i) => DateTime(start.year, start.month, start.day + i);

    final span = startNowChange(points);
    final header = span == null
        ? 'No readings yet'
        : 'Start ${fmtLbs(span.start)} · Now ${fmtLbs(span.now)} · '
            '${_signed(span.change)} lbs';

    // Readings inside the window, x = day index.
    final readingSpots = <FlSpot>[
      for (final p in points)
        if (calendarDaysBetween(start, p.at) >= 0 &&
            calendarDaysBetween(p.at, today) >= 0)
          FlSpot(calendarDaysBetween(start, p.at).toDouble(), p.lbs),
    ];
    // 7-day average at each day in the window (all readings feed it, so the
    // window's first days still see readings just before it). Gaps break
    // the line (FlSpot.nullSpot) where fewer than 2 readings.
    final avgSpots = <FlSpot>[
      for (var i = 0; i < n; i++)
        () {
          final a = weightAvgEndingOn(points, dayAt(i));
          return a == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), a);
        }(),
    ];

    final ys = [
      ...readingSpots.map((s) => s.y),
      ...avgSpots.where((s) => s != FlSpot.nullSpot).map((s) => s.y),
      ?target,
    ];

    Widget chart;
    if (ys.isEmpty) {
      chart = Center(
        child: Text('No readings in the last $n days',
            style: TextStyle(color: scheme.onSurfaceVariant)),
      );
    } else {
      final lo = ys.reduce(math.min), hi = ys.reduce(math.max);
      final pad = math.max(1.0, (hi - lo) * 0.1);
      chart = LineChart(
        LineChartData(
          minX: 0,
          maxX: (n - 1).toDouble(),
          minY: (lo - pad).floorToDouble(),
          maxY: (hi + pad).ceilToDouble(),
          gridData: const FlGridData(drawVerticalLine: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 44,
                getTitlesWidget: (v, meta) => Text(v.toStringAsFixed(0),
                    style: theme.textTheme.bodySmall),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: 30,
                getTitlesWidget: (v, meta) {
                  final d = dayAt(v.round());
                  return Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('${d.month}/${d.day}',
                        style: theme.textTheme.bodySmall),
                  );
                },
              ),
            ),
          ),
          extraLinesData: ExtraLinesData(horizontalLines: [
            if (target != null)
              HorizontalLine(
                y: target!,
                color: Colors.green.shade600,
                strokeWidth: 1.5,
                dashArray: [6, 4],
              ),
          ]),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    s.barIndex == 0
                        ? '${fmtLbs(s.y)} lbs\n${fmtReadingDate(dayAt(s.x.round()))}'
                        : 'avg ${fmtLbs(s.y)}',
                    TextStyle(
                        color: scheme.onInverseSurface,
                        fontWeight:
                            s.barIndex == 0 ? FontWeight.bold : FontWeight.normal),
                  ),
              ],
            ),
          ),
          lineBarsData: [
            // 0: readings as points only.
            LineChartBarData(
              spots: readingSpots,
              color: Colors.transparent,
              barWidth: 0,
              dotData: FlDotData(
                getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                  radius: 3.5,
                  color: scheme.primary,
                  strokeWidth: 0,
                ),
              ),
            ),
            // 1: 7-day rolling average.
            LineChartBarData(
              spots: avgSpots,
              color: scheme.tertiary,
              barWidth: 2,
              dotData: const FlDotData(show: false),
            ),
          ],
        ),
      );
    }

    Widget key(Widget mark, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [mark, const SizedBox(width: 6), Text(label, style: theme.textTheme.bodySmall)],
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(header, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Last $n days',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Expanded(child: chart),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              key(Icon(Icons.circle, size: 10, color: scheme.primary), 'Readings'),
              key(Container(width: 16, height: 2, color: scheme.tertiary), '7-day avg'),
              if (target != null)
                key(Container(width: 16, height: 2, color: Colors.green.shade600),
                    'Target ${fmtLbs(target!)}'),
            ],
          ),
        ],
      ),
    );
  }
}
