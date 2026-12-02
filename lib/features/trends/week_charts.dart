import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:calorie_tracking_app/features/history/history_format.dart';
import 'package:calorie_tracking_app/features/trends/week_data.dart';
import 'package:calorie_tracking_app/features/trends/week_format.dart';
import 'package:calorie_tracking_app/features/weight/weight_format.dart';

/// Slice 4 FSD §3.6 (T2) — Week stacked charts + supplement grid. Stage 5c.
/// Decided 2026-12-02: bars for daily values, dashed target / limit line,
/// rolling-average line; compact (~120 px) charts.
const double kWeekChartHeight = 120;

const _avgColor = Colors.deepOrange;
final _targetColor = Colors.green.shade600;

/// Shared x-axis: Mon..Sun at x = 0..6, half a slot of padding each side.
FlTitlesData _titles(BuildContext context, {double leftReserved = 40}) {
  final small = Theme.of(context).textTheme.bodySmall;
  return FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: leftReserved,
        getTitlesWidget: (v, meta) =>
            v == meta.max ? const SizedBox.shrink() : Text(fmtNum(v), style: small),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 20,
        interval: 1,
        getTitlesWidget: (v, meta) {
          final i = v.round();
          if (v != i || i < 0 || i >= kWeekDays) return const SizedBox.shrink();
          return Text(kWeekdayInitials[i], style: small);
        },
      ),
    ),
  );
}

/// F4: fasting days shaded (all false until Stage 6).
RangeAnnotations _fastShading(WeekData w, Color c) => RangeAnnotations(
      verticalRangeAnnotations: [
        for (var i = 0; i < kWeekDays; i++)
          if (w.fasting[i])
            VerticalRangeAnnotation(x1: i - 0.5, x2: i + 0.5, color: c),
      ],
    );

List<FlSpot> _lineSpots(List<double?> ys) => [
      for (var i = 0; i < ys.length; i++)
        ys[i] == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), ys[i]!),
    ];

/// One metric chart: bars (met = primary, missed = grey, today = faint
/// primary), dashed target / limit, rolling-average line where present.
class WeekMetricChart extends StatelessWidget {
  final WeekData week;
  final MetricSeries series;

  /// Mon..Sun scorecard cells for this metric (bar colour).
  final List<CellState> cells;

  const WeekMetricChart(
      {super.key, required this.week, required this.series, required this.cells});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final avg = series.average;
    final ys = [
      series.target,
      ...series.values.whereType<double>(),
      ...?avg?.whereType<double>(),
    ];
    final maxY = math.max(1.0, ys.reduce(math.max) * 1.15);

    Color barColor(int i) => switch (cells[i]) {
          CellState.met => scheme.primary,
          CellState.missed => scheme.outline,
          CellState.inProgress => scheme.primary.withValues(alpha: 0.35),
          _ => scheme.outline, // e.g. 0 kcal fasting day (no bar height)
        };

    // Bars drawn as thick vertical segments so the avg line shares the
    // chart (fl_chart BarChart can't overlay a line series).
    final bars = <LineChartBarData>[
      for (var i = 0; i < kWeekDays; i++)
        if (series.values[i] != null && series.values[i]! > 0)
          LineChartBarData(
            spots: [
              FlSpot(i.toDouble(), 0),
              FlSpot(i.toDouble(), series.values[i]!),
            ],
            color: barColor(i),
            barWidth: 18,
            isStrokeCapRound: false,
            dotData: const FlDotData(show: false),
          ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(chartTitle(series), style: text.titleSmall),
        const SizedBox(height: 6),
        SizedBox(
          height: kWeekChartHeight,
          child: LineChart(
            LineChartData(
              minX: -0.5,
              maxX: kWeekDays - 0.5,
              minY: 0,
              maxY: maxY,
              lineTouchData: const LineTouchData(enabled: false),
              gridData: const FlGridData(drawVerticalLine: false),
              borderData: FlBorderData(show: false),
              titlesData: _titles(context),
              rangeAnnotations:
                  _fastShading(week, scheme.surfaceContainerHighest),
              extraLinesData: ExtraLinesData(horizontalLines: [
                HorizontalLine(
                  y: series.target,
                  color: _targetColor,
                  strokeWidth: 1.5,
                  dashArray: [6, 4],
                ),
              ]),
              lineBarsData: [
                ...bars,
                if (avg != null && avg.any((a) => a != null))
                  LineChartBarData(
                    spots: _lineSpots(avg),
                    color: _avgColor,
                    barWidth: 2,
                    dotData: const FlDotData(show: false),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Weight: readings as dots (gaps where none), 7-day avg line, target.
class WeekWeightChart extends StatelessWidget {
  final WeekData week;
  const WeekWeightChart({super.key, required this.week});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final w = week.weight;
    final title = w.target == null
        ? 'Weight'
        : 'Weight · target ${fmtLbs(w.target!)} lbs';
    if (!w.hasReadings) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.titleSmall),
          const SizedBox(height: 4),
          Text('No readings this week',
              style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      );
    }
    final ys = [
      ...w.readings.whereType<double>(),
      ...w.average.whereType<double>(),
      if (w.target != null) w.target!,
    ];
    final lo = ys.reduce(math.min), hi = ys.reduce(math.max);
    final pad = math.max(1.0, (hi - lo) * 0.15);
    final readingSpots = [
      for (var i = 0; i < kWeekDays; i++)
        if (w.readings[i] != null) FlSpot(i.toDouble(), w.readings[i]!),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.titleSmall),
        const SizedBox(height: 6),
        SizedBox(
          height: kWeekChartHeight,
          child: LineChart(
            LineChartData(
              minX: -0.5,
              maxX: kWeekDays - 0.5,
              minY: (lo - pad).floorToDouble(),
              maxY: (hi + pad).ceilToDouble(),
              lineTouchData: const LineTouchData(enabled: false),
              gridData: const FlGridData(drawVerticalLine: false),
              borderData: FlBorderData(show: false),
              titlesData: _titles(context),
              rangeAnnotations:
                  _fastShading(week, scheme.surfaceContainerHighest),
              extraLinesData: ExtraLinesData(horizontalLines: [
                if (w.target != null)
                  HorizontalLine(
                    y: w.target!,
                    color: _targetColor,
                    strokeWidth: 1.5,
                    dashArray: [6, 4],
                  ),
              ]),
              lineBarsData: [
                LineChartBarData(
                  spots: readingSpots,
                  color: Colors.transparent,
                  barWidth: 0,
                  dotData: FlDotData(
                    getDotPainter: (s, p, b, i) => FlDotCirclePainter(
                      radius: 4,
                      color: scheme.primary,
                      strokeWidth: 0,
                    ),
                  ),
                ),
                if (w.average.any((a) => a != null))
                  LineChartBarData(
                    spots: _lineSpots(w.average),
                    color: _avgColor,
                    barWidth: 2,
                    dotData: const FlDotData(show: false),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One shared key above the charts.
class WeekChartKey extends StatelessWidget {
  const WeekChartKey({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    Widget key(Widget mark, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [mark, const SizedBox(width: 6), Text(label, style: small)],
        );
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        key(Container(width: 10, height: 10, color: scheme.primary), 'Met'),
        key(Container(width: 10, height: 10, color: scheme.outline), 'Missed'),
        key(Container(width: 16, height: 2, color: _targetColor),
            'Target / limit'),
        key(Container(width: 16, height: 2, color: _avgColor), '7-day avg'),
      ],
    );
  }
}

/// Supplements grid (shown, not scored): same glyphs as the scorecard.
class WeekSupplementGrid extends StatelessWidget {
  final WeekData week;
  final Widget Function(CellState) cell;
  final Widget Function(int) dayHead;
  final double labelWidth;

  const WeekSupplementGrid({
    super.key,
    required this.week,
    required this.cell,
    required this.dayHead,
    required this.labelWidth,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Supplements', style: text.titleSmall),
        const SizedBox(height: 6),
        Table(
          columnWidths: {0: FixedColumnWidth(labelWidth)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            TableRow(children: [
              const SizedBox.shrink(),
              for (var i = 0; i < kWeekDays; i++) dayHead(i),
            ]),
            for (final r in week.supplements)
              TableRow(children: [
                Text(supplementLabel(r), overflow: TextOverflow.ellipsis),
                for (final c in r.cells) cell(c),
              ]),
          ],
        ),
      ],
    );
  }
}
