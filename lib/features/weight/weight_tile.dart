import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/data/app_database.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_stats.dart';

/// Today Weight tile (Slice 4 FSD §3.3, W6–W8, G3–G4). Shown by the caller
/// when a target is set OR any reading exists (G3, stated exception to D8).
class WeightTile extends StatelessWidget {
  /// Active readings, oldest first.
  final List<WeightEntry> readings;
  final double? target;
  final VoidCallback? onTap;

  const WeightTile({
    super.key,
    required this.readings,
    this.target,
    this.onTap,
  });

  /// Sparkline span: the last 30 days of readings (matches the change line).
  static const int sparkDays = 30;

  static String _signed(double d) {
    if (d.abs() < 0.05) return '0.0';
    return d < 0 ? '−${fmtLbs(-d)}' : '+${fmtLbs(d)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    final now = DateTime.now();
    final points = [for (final r in readings) WeightPoint(r.entryTimestamp, r.weight)];
    final latest = readings.isEmpty ? null : readings.last;

    final lines = <Widget>[];
    if (latest == null) {
      lines.add(Text('No readings yet', style: small));
    } else {
      final when = isSameLocalDay(latest.entryTimestamp, now)
          ? 'Today'
          : fmtReadingDate(latest.entryTimestamp);
      lines.add(Text('${fmtLbs(latest.weight)} lbs · $when',
          style: theme.textTheme.titleMedium));
      final c = thirtyDayChange(points);
      if (c != null) {
        lines.add(Text(
            c.sinceFirst
                ? '${_signed(c.delta)} lbs since first reading'
                : '${_signed(c.delta)} lbs in ${c.days} days',
            style: small));
      }
      final avg = weightAvgEndingOn(points, localDay(now));
      lines.add(Text('7-day avg ${avg == null ? '—' : '${fmtLbs(avg)} lbs'}',
          style: small));
    }
    if (target != null) {
      final left = latest == null ? null : latest.weight - target!;
      lines.add(Text(
          left == null
              ? 'Target ${fmtLbs(target!)}'
              : left > 0
                  ? 'Target ${fmtLbs(target!)} · ${fmtLbs(left)} to go'
                  : 'Target ${fmtLbs(target!)} · reached',
          style: small));
    }

    final spark = points
        .where((p) =>
            calendarDaysBetween(p.at, now) < sparkDays &&
            !p.at.isAfter(now))
        .toList();

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Weight',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 16)),
                    const SizedBox(height: 4),
                    ...lines,
                  ],
                ),
              ),
              if (spark.length >= 2)
                SizedBox(
                  width: 110,
                  height: 48,
                  child: _Sparkline(spark, color: theme.colorScheme.primary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sparkline extends StatelessWidget {
  final List<WeightPoint> points;
  final Color color;
  const _Sparkline(this.points, {required this.color});

  @override
  Widget build(BuildContext context) {
    final t0 = points.first.at;
    final spots = [
      for (final p in points)
        FlSpot(p.at.difference(t0).inMinutes / (60 * 24), p.lbs),
    ];
    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            color: color,
            barWidth: 2,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }
}
